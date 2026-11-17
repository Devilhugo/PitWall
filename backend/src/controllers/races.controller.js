/**
 * Calendrier, résultats, et administration des courses (saisie WEC notamment).
 */
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { buildUpdate } = require('../utils/sql');
const { recomputeRaceScores, POLE_SESSIONS } = require('../services/scoring.service');

const RACE_UPDATABLE = { round: 'round', name: 'name', circuit: 'circuit', country: 'country', startAt: 'start_at' };

async function list(req, res) {
  const series = req.query.series || null;
  const year = req.query.year ? parseId(req.query.year, 'year') : null;
  const { rows } = await query(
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
  res.json(rows);
}

async function results(req, res) {
  const raceId = parseId(req.params.id);
  const sessionType = req.query.session || 'RACE';
  const { rows } = await query(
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
  res.json(rows);
}

/** Admin : crée une course et ses sessions en une seule transaction. */
async function create(req, res) {
  const { seasonId, round, name, circuit, country, startAt, sessions = [] } = req.body;
  const race = await withTransaction(async (client) => {
    const { rows: [created] } = await client.query(
      `INSERT INTO races (season_id, round, name, circuit, country, start_at)
       VALUES ($1, $2, $3, $4, $5, $6) RETURNING *`,
      [seasonId, round, name, circuit, country, startAt],
    );
    if (sessions.length) {
      await client.query(
        `INSERT INTO sessions (race_id, type, start_at)
         SELECT $1, u.type, u.start_at FROM unnest($2::text[], $3::timestamptz[]) AS u(type, start_at)`,
        [created.id, sessions.map((s) => s.type), sessions.map((s) => s.startAt)],
      );
    }
    return created;
  });
  res.status(201).json(race);
}

async function update(req, res) {
  const { rows: [race] } = await query(buildUpdate('races', parseId(req.params.id), req.body, RACE_UPDATABLE));
  if (!race) throw new HttpError(404, 'Course introuvable');
  res.json(race);
}

async function remove(req, res) {
  const { rowCount } = await query('DELETE FROM races WHERE id = $1', [parseId(req.params.id)]);
  if (!rowCount) throw new HttpError(404, 'Course introuvable');
  res.status(204).end();
}

/**
 * Admin : remplace les résultats d'une session, puis recalcule les pronostics
 * si la session influe sur le score (course ou qualifications).
 */
async function setSessionResults(req, res) {
  const sessionId = parseId(req.params.id);
  const { results: rows } = req.body;
  if (!Array.isArray(rows) || rows.length === 0) throw new HttpError(400, 'results doit être une liste non vide');

  const outcome = await withTransaction(async (client) => {
    const { rows: [session] } = await client.query('SELECT * FROM sessions WHERE id = $1', [sessionId]);
    if (!session) throw new HttpError(404, 'Session introuvable');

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

    const affectsScores = session.type === 'RACE' || POLE_SESSIONS.includes(session.type);
    const scored = affectsScores ? await recomputeRaceScores(session.race_id, client) : 0;
    return { inserted: rows.length, predictionsScored: scored };
  });
  res.json(outcome);
}

module.exports = { list, results, create, update, remove, setSessionResults };
