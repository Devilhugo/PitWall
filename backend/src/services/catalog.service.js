/**
 * Écriture du référentiel sportif (saisons, équipes, pilotes, engagements, courses, résultats).
 * Fonctions partagées par l'import F1 (Jolpica), l'import WEC (fichier JSON) et les routes admin.
 *
 * Toutes les écritures sont des upserts sur une clé stable (ref, numéro de voiture, manche…) :
 * un import peut être relancé autant de fois que nécessaire. Les identifiants ne changent pas,
 * donc les pronostics existants restent valides.
 */
const { upsert } = require('../utils/sql');

async function seriesId(db, code) {
  const { rows: [series] } = await db.query('SELECT id FROM series WHERE code = $1', [code]);
  if (!series) throw new Error(`Championnat inconnu : ${code} (lancer npm run db:init)`);
  return series.id;
}

async function ensureSeason(db, seriesCode, year) {
  const series = await seriesId(db, seriesCode);
  return upsert(db, 'seasons', { series_id: series, year }, ['series_id', 'year']);
}

async function categoryIds(db, seriesCode) {
  const { rows } = await db.query(
    'SELECT c.code, c.id FROM categories c JOIN series s ON s.id = c.series_id WHERE s.code = $1', [seriesCode],
  );
  return Object.fromEntries(rows.map((r) => [r.code, r.id]));
}

const upsertTeam = (db, t) => upsert(db, 'teams', {
  series_id: t.seriesId, ref: t.ref, name: t.name, color: t.color ?? '#888888', nationality: t.nationality ?? null,
}, ['series_id', 'ref']);

const upsertDriver = (db, d) => upsert(db, 'drivers', {
  ref: d.ref, first_name: d.firstName, last_name: d.lastName, code: d.code ?? null,
  nationality: d.nationality ?? null, birth_date: d.birthDate ?? null,
}, ['ref']);

const upsertEntry = (db, e) => upsert(db, 'entries', {
  season_id: e.seasonId, car_number: e.carNumber, team_id: e.teamId,
  category_id: e.categoryId ?? null, car_model: e.carModel ?? null,
}, ['season_id', 'car_number']);

/**
 * Remplace l'équipage d'une voiture. Seules les différences sont écrites
 * (les triggers ne "rafraîchissent" l'engagement que si l'équipage change vraiment).
 * @param {{driverId:number, rounds:number[]|null}[]} crew
 */
async function setCrew(db, entryId, crew) {
  await db.query('DELETE FROM entry_drivers WHERE entry_id = $1 AND NOT (driver_id = ANY ($2))', [entryId, crew.map((c) => c.driverId)]);
  for (const { driverId, rounds } of crew) {
    await db.query(
      `INSERT INTO entry_drivers (entry_id, driver_id, rounds) VALUES ($1, $2, $3)
       ON CONFLICT (entry_id, driver_id) DO UPDATE SET rounds = EXCLUDED.rounds
       WHERE entry_drivers.rounds IS DISTINCT FROM EXCLUDED.rounds`,
      [entryId, driverId, rounds ?? null],
    );
  }
}

const upsertRace = (db, r) => upsert(db, 'races', {
  season_id: r.seasonId, round: r.round, name: r.name, circuit: r.circuit ?? null,
  country: r.country ?? null, start_at: r.startAt,
}, ['season_id', 'round']);

/**
 * Synchronise les sessions importées d'une course (clé : ref). Les sessions importées
 * qui ont disparu de la source sont supprimées ; les sessions saisies à la main (ref NULL) sont conservées.
 * @returns {Promise<Record<string, number>>} ref -> id de session
 */
async function syncSessions(db, raceId, sessions) {
  const ids = {};
  for (const s of sessions) {
    ids[s.ref] = await upsert(db, 'sessions', { race_id: raceId, ref: s.ref, type: s.type, start_at: s.startAt }, ['race_id', 'ref']);
  }
  await db.query(
    'DELETE FROM sessions WHERE race_id = $1 AND ref IS NOT NULL AND NOT (ref = ANY ($2))', [raceId, Object.keys(ids)],
  );
  return ids;
}

/**
 * Remplace les résultats d'une session par ceux fournis (upsert + suppression des lignes absentes).
 * @param {{entryId:number, teamId?:number|null, position?:number|null, classPosition?:number|null, points?:number, status?:string}[]} rows
 */
async function syncResults(db, sessionId, rows) {
  for (const r of rows) {
    await upsert(db, 'results', {
      session_id: sessionId, entry_id: r.entryId, team_id: r.teamId ?? null, position: r.position ?? null,
      class_position: r.classPosition ?? null, points: r.points ?? 0, status: r.status ?? 'FINISHED',
    }, ['session_id', 'entry_id']);
  }
  await db.query(
    'DELETE FROM results WHERE session_id = $1 AND NOT (entry_id = ANY ($2))', [sessionId, rows.map((r) => r.entryId)],
  );
}

module.exports = {
  seriesId, ensureSeason, categoryIds, upsertTeam, upsertDriver, upsertEntry, setCrew, upsertRace, syncSessions, syncResults,
};
