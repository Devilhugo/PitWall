/**
 * races.controller.js — calendrier, résultats, et routes ADMIN pour saisir les courses.
 *
 * Vocabulaire :
 *  - une course ("race") = un week-end de course, ex. "Grand Prix de Monaco" ;
 *  - une session = une partie de ce week-end : essais (PRACTICE), qualifications (QUALIFYING),
 *    Hyperpole (WEC), sprint (F1), course (RACE)…
 *  - un résultat = la place d'une voiture dans une session.
 */
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { buildUpdate } = require('../utils/sql');
const { recomputeRaceScores, POLE_SESSIONS } = require('../services/scoring.service');

// Champs modifiables par PUT /races/:id : "nom JSON" -> "colonne"
const RACE_UPDATABLE = { round: 'round', name: 'name', circuit: 'circuit', country: 'country', startAt: 'start_at' };

/**
 * GET /races?series=wec&year=2026 — le calendrier (filtres facultatifs).
 * Chaque course contient la liste de ses sessions, triées par heure.
 */
async function list(req, res) {
  const series = req.query.series || null;
  let year = null;
  if (req.query.year) {
    year = parseId(req.query.year, 'year');
  }

  // json_agg(...) regroupe les sessions de chaque course dans un tableau JSON.
  // FILTER (WHERE s.id IS NOT NULL) évite une session "vide" pour une course sans sessions.
  const result = await query(
    `SELECT r.*, sr.code AS series, se.year,
            COALESCE(json_agg(json_build_object('id', s.id, 'type', s.type, 'start_at', s.start_at) ORDER BY s.start_at)
                     FILTER (WHERE s.id IS NOT NULL), '[]') AS sessions
       FROM races r
       JOIN seasons se ON se.id = r.season_id
       JOIN series sr  ON sr.id = se.series_id
       LEFT JOIN sessions s ON s.race_id = r.id
      WHERE ($1::text IS NULL OR sr.code = $1) AND ($2::int IS NULL OR se.year = $2)
      GROUP BY r.id, sr.code, se.year
      ORDER BY r.start_at`,
    [series, year],
  );
  res.json(result.rows);
}

/**
 * GET /races/:id/results?session=QUALIFYING — résultats d'une session (la course par défaut).
 * Chaque ligne = une voiture, avec son équipe et la liste de ses pilotes.
 * Tri : par catégorie (F1 = pas de catégorie, en premier), puis par position.
 */
async function results(req, res) {
  const raceId = parseId(req.params.id);
  const sessionType = req.query.session || 'RACE';

  const result = await query(
    `SELECT res.position, res.class_position, res.points::float AS points, res.status,
            e.id AS entry_id, e.car_number, t.name AS team, t.color, c.code AS category,
            json_agg(json_build_object('id', d.id, 'first_name', d.first_name, 'last_name', d.last_name, 'code', d.code)) AS drivers
       FROM results res
       JOIN sessions s ON s.id = res.session_id
       JOIN entries e  ON e.id = res.entry_id
       JOIN teams t    ON t.id = COALESCE(res.team_id, e.team_id)
       LEFT JOIN categories c    ON c.id = e.category_id
       LEFT JOIN entry_drivers ed ON ed.entry_id = e.id
       LEFT JOIN drivers d       ON d.id = ed.driver_id
      WHERE s.race_id = $1 AND s.type = $2
      GROUP BY res.id, e.id, t.id, c.code
      ORDER BY c.code NULLS FIRST, COALESCE(res.class_position, res.position) NULLS LAST`,
    [raceId, sessionType],
  );
  res.json(result.rows);
}

/** POST /races (admin) — crée une course et ses sessions d'un seul coup (tout ou rien). */
async function create(req, res) {
  const { seasonId, round, name, circuit, country, startAt } = req.body;
  const sessions = req.body.sessions || [];

  const race = await withTransaction(async (client) => {
    const inserted = await client.query(
      `INSERT INTO races (season_id, round, name, circuit, country, start_at)
       VALUES ($1, $2, $3, $4, $5, $6) RETURNING *`,
      [seasonId, round, name, circuit, country, startAt],
    );
    const created = inserted.rows[0];

    if (sessions.length > 0) {
      // unnest(...) transforme deux listes en lignes : on insère toutes les sessions en une requête.
      const types = sessions.map((s) => s.type);
      const startTimes = sessions.map((s) => s.startAt);
      await client.query(
        `INSERT INTO sessions (race_id, type, start_at)
         SELECT $1, u.type, u.start_at FROM unnest($2::text[], $3::timestamptz[]) AS u(type, start_at)`,
        [created.id, types, startTimes],
      );
    }
    return created;
  });

  res.status(201).json(race);
}

/** PUT /races/:id (admin) — modifie une course. */
async function update(req, res) {
  const id = parseId(req.params.id);
  const result = await query(buildUpdate('races', id, req.body, RACE_UPDATABLE));
  const race = result.rows[0];
  if (!race) {
    throw new HttpError(404, 'Course introuvable');
  }
  res.json(race);
}

/** DELETE /races/:id (admin) */
async function remove(req, res) {
  const id = parseId(req.params.id);
  const result = await query('DELETE FROM races WHERE id = $1', [id]);
  if (result.rowCount === 0) {
    throw new HttpError(404, 'Course introuvable');
  }
  res.status(204).end();
}

/**
 * PUT /sessions/:id/results (admin) — remplace TOUS les résultats d'une session.
 * Corps : { results: [{ entryId, position, classPosition, points, status }, …] }
 * Si c'est la course ou les qualifications, les scores des pronostics sont recalculés.
 */
async function setSessionResults(req, res) {
  const sessionId = parseId(req.params.id);
  const rows = req.body.results;
  if (!Array.isArray(rows) || rows.length === 0) {
    throw new HttpError(400, 'results doit être une liste non vide');
  }

  const outcome = await withTransaction(async (client) => {
    const found = await client.query('SELECT * FROM sessions WHERE id = $1', [sessionId]);
    const session = found.rows[0];
    if (!session) {
      throw new HttpError(404, 'Session introuvable');
    }

    // On efface les anciens résultats puis on insère les nouveaux (en une seule requête grâce à unnest).
    await client.query('DELETE FROM results WHERE session_id = $1', [sessionId]);
    await client.query(
      `INSERT INTO results (session_id, entry_id, position, class_position, points, status)
       SELECT $1, u.* FROM unnest($2::int[], $3::int[], $4::int[], $5::numeric[], $6::text[])
         AS u(entry_id, position, class_position, points, status)`,
      [
        sessionId,
        rows.map((r) => r.entryId),
        rows.map((r) => r.position ?? null),
        rows.map((r) => r.classPosition ?? null),
        rows.map((r) => r.points ?? 0),
        rows.map((r) => r.status ?? 'FINISHED'),
      ],
    );

    let predictionsScored = 0;
    const affectsScores = session.type === 'RACE' || POLE_SESSIONS.includes(session.type);
    if (affectsScores) {
      predictionsScored = await recomputeRaceScores(session.race_id, client);
    }
    return { inserted: rows.length, predictionsScored };
  });

  res.json(outcome);
}

module.exports = { list, results, create, update, remove, setSessionResults };
