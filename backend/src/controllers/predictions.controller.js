/**
 * Pronostics : un par utilisateur, par ligue et par course.
 * Règles métier : membre de la ligue, même championnat que la ligue, avant la deadline,
 * engagements existants sur la saison de la course, tous différents et dans la bonne catégorie
 * (WEC : podium et pole en Hypercar, "catégorie gagnante" = vainqueur LMGT3).
 */
const { query } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { assertMember } = require('./leagues.controller');
const { POLE_SESSIONS, PODIUM_CATEGORY, CLASS_WINNER_CATEGORY } = require('../services/scoring.service');

/**
 * Charge une course avec sa deadline de pronostic :
 * début des qualifications (ou Hyperpole), à défaut le départ de la course.
 */
async function loadRace(raceId) {
  const { rows: [race] } = await query(
    `SELECT r.id, r.season_id, sr.code AS series,
            COALESCE(MIN(s.start_at) FILTER (WHERE s.type = ANY ($2)), r.start_at) AS deadline
       FROM races r
       JOIN seasons se ON se.id = r.season_id
       JOIN series sr  ON sr.id = se.series_id
       LEFT JOIN sessions s ON s.race_id = r.id
      WHERE r.id = $1
      GROUP BY r.id, sr.code`,
    [raceId, POLE_SESSIONS],
  );
  if (!race) throw new HttpError(404, 'Course introuvable');
  return race;
}

function assertBeforeDeadline(race) {
  if (new Date() >= race.deadline) throw new HttpError(409, 'Les pronostics sont fermés pour cette course', 'DEADLINE_PASSED');
}

/** Valide les choix et vérifie qu'ils correspondent à des voitures engagées sur la saison, dans la bonne catégorie. */
async function parsePicks(body, race) {
  const picks = {
    p1: parseId(body.p1EntryId, 'p1EntryId'),
    p2: parseId(body.p2EntryId, 'p2EntryId'),
    p3: parseId(body.p3EntryId, 'p3EntryId'),
    pole: body.poleEntryId ? parseId(body.poleEntryId, 'poleEntryId') : null,
    classWinner: body.classWinnerEntryId ? parseId(body.classWinnerEntryId, 'classWinnerEntryId') : null,
  };
  if (new Set([picks.p1, picks.p2, picks.p3]).size !== 3) throw new HttpError(400, 'Le podium doit contenir 3 voitures différentes');
  const winnerCategory = CLASS_WINNER_CATEGORY[race.series];
  if (picks.classWinner && !winnerCategory) throw new HttpError(400, 'Pas de pronostic de catégorie pour ce championnat');

  const ids = [...new Set(Object.values(picks).filter(Boolean))];
  const { rows } = await query(
    `SELECT e.id, c.code AS category FROM entries e LEFT JOIN categories c ON c.id = e.category_id
      WHERE e.id = ANY ($1) AND e.season_id = $2`,
    [ids, race.season_id],
  );
  if (rows.length !== ids.length) throw new HttpError(400, 'Voiture inconnue pour cette saison');

  const categoryOf = new Map(rows.map((r) => [r.id, r.category]));
  const podiumCategory = PODIUM_CATEGORY[race.series] ?? null;
  const mainPicks = [picks.p1, picks.p2, picks.p3, picks.pole].filter(Boolean);
  if (mainPicks.some((id) => categoryOf.get(id) !== podiumCategory)) {
    throw new HttpError(400, `Le podium et la pole se pronostiquent en ${podiumCategory}`);
  }
  if (picks.classWinner && categoryOf.get(picks.classWinner) !== winnerCategory) {
    throw new HttpError(400, `La catégorie gagnante se pronostique en ${winnerCategory}`);
  }
  return picks;
}

/** Contrôles communs à la création et à la modification. */
async function validate(userId, leagueId, raceId, body) {
  const league = await assertMember(leagueId, userId);
  const race = await loadRace(raceId);
  if (league.series !== race.series) throw new HttpError(400, 'Cette course n\'appartient pas au championnat de la ligue');
  assertBeforeDeadline(race);
  return parsePicks(body, race);
}

async function listMine(req, res) {
  const leagueId = req.query.leagueId ? parseId(req.query.leagueId, 'leagueId') : null;
  const raceId = req.query.raceId ? parseId(req.query.raceId, 'raceId') : null;
  const { rows } = await query(
    `SELECT * FROM predictions
      WHERE user_id = $1 AND ($2::int IS NULL OR league_id = $2) AND ($3::int IS NULL OR race_id = $3)
      ORDER BY created_at DESC`,
    [req.user.id, leagueId, raceId],
  );
  res.json(rows);
}

/**
 * Création OU mise à jour (upsert) : rend l'envoi idempotent, indispensable pour la file
 * d'attente hors ligne du mobile qui peut renvoyer plusieurs fois le même pronostic.
 */
async function upsert(req, res) {
  const leagueId = parseId(req.body.leagueId, 'leagueId');
  const raceId = parseId(req.body.raceId, 'raceId');
  const picks = await validate(req.user.id, leagueId, raceId, req.body);

  const { rows: [prediction] } = await query(
    `INSERT INTO predictions (user_id, league_id, race_id, p1_entry_id, p2_entry_id, p3_entry_id, pole_entry_id, class_winner_entry_id)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
     ON CONFLICT (user_id, league_id, race_id) DO UPDATE SET
       p1_entry_id = EXCLUDED.p1_entry_id, p2_entry_id = EXCLUDED.p2_entry_id, p3_entry_id = EXCLUDED.p3_entry_id,
       pole_entry_id = EXCLUDED.pole_entry_id, class_winner_entry_id = EXCLUDED.class_winner_entry_id, updated_at = now()
     RETURNING *, (xmax = 0) AS created`,
    [req.user.id, leagueId, raceId, picks.p1, picks.p2, picks.p3, picks.pole, picks.classWinner],
  );
  const { created, ...body } = prediction;
  res.status(created ? 201 : 200).json(body);
}

async function loadOwn(id, userId) {
  const { rows: [prediction] } = await query('SELECT * FROM predictions WHERE id = $1 AND user_id = $2', [id, userId]);
  if (!prediction) throw new HttpError(404, 'Pronostic introuvable');
  return prediction;
}

async function update(req, res) {
  const current = await loadOwn(parseId(req.params.id), req.user.id);
  const picks = await validate(req.user.id, current.league_id, current.race_id, req.body);
  const { rows: [prediction] } = await query(
    `UPDATE predictions SET p1_entry_id = $2, p2_entry_id = $3, p3_entry_id = $4, pole_entry_id = $5,
            class_winner_entry_id = $6, updated_at = now()
      WHERE id = $1 RETURNING *`,
    [current.id, picks.p1, picks.p2, picks.p3, picks.pole, picks.classWinner],
  );
  res.json(prediction);
}

async function remove(req, res) {
  const current = await loadOwn(parseId(req.params.id), req.user.id);
  assertBeforeDeadline(await loadRace(current.race_id));
  await query('DELETE FROM predictions WHERE id = $1', [current.id]);
  res.status(204).end();
}

module.exports = { listMine, upsert, update, remove };
