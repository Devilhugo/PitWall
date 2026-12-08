/**
 * catalog.service.js — écrit le "référentiel" sportif en base :
 * saisons, équipes, pilotes, engagements (voitures), courses, sessions et résultats.
 *
 * Ces fonctions sont partagées par l'import F1, l'import WEC et les routes admin.
 *
 * Toutes utilisent un "upsert" (insérer ou mettre à jour) sur une clé stable
 * (référence, numéro de voiture, numéro de manche…). Conséquences :
 *  - on peut relancer un import autant de fois qu'on veut, sans créer de doublons ;
 *  - les identifiants (id) ne changent pas, donc les pronostics existants restent valides.
 */
const { upsert } = require('../utils/sql');

/** id d'un championnat à partir de son code ('f1' ou 'wec'). */
async function seriesId(db, code) {
  const result = await db.query('SELECT id FROM series WHERE code = $1', [code]);
  if (result.rows.length === 0) {
    throw new Error(`Championnat inconnu : ${code} (lancer npm run db:init)`);
  }
  return result.rows[0].id;
}

/** Crée la saison si besoin et renvoie son id. */
async function ensureSeason(db, seriesCode, year) {
  const id = await seriesId(db, seriesCode);
  return upsert(db, 'seasons', { series_id: id, year }, ['series_id', 'year']);
}

/** Catégories d'un championnat : { HYPERCAR: 1, LMGT3: 2 } */
async function categoryIds(db, seriesCode) {
  const result = await db.query(
    'SELECT c.code, c.id FROM categories c JOIN series s ON s.id = c.series_id WHERE s.code = $1',
    [seriesCode],
  );
  const ids = {};
  for (const row of result.rows) {
    ids[row.code] = row.id;
  }
  return ids;
}

/** Équipe, identifiée par (championnat, ref). */
function upsertTeam(db, team) {
  return upsert(db, 'teams', {
    series_id: team.seriesId,
    ref: team.ref,
    name: team.name,
    color: team.color ?? '#888888', // gris si pas de couleur connue
    nationality: team.nationality ?? null,
  }, ['series_id', 'ref']);
}

/** Pilote, identifié par sa ref (ex. "f1:max_verstappen", "wec:sebastien-buemi"). */
function upsertDriver(db, driver) {
  return upsert(db, 'drivers', {
    ref: driver.ref,
    first_name: driver.firstName,
    last_name: driver.lastName,
    code: driver.code ?? null,
    nationality: driver.nationality ?? null,
    birth_date: driver.birthDate ?? null,
  }, ['ref']);
}

/** Engagement (= une voiture d'une saison), identifié par (saison, numéro de voiture). */
function upsertEntry(db, entry) {
  return upsert(db, 'entries', {
    season_id: entry.seasonId,
    car_number: entry.carNumber,
    team_id: entry.teamId,
    category_id: entry.categoryId ?? null,
    car_model: entry.carModel ?? null,
  }, ['season_id', 'car_number']);
}

/**
 * Remplace l'équipage d'une voiture.
 * On n'écrit que les différences : les pilotes retirés sont supprimés, les autres ajoutés ou mis à jour.
 * (Ainsi la voiture n'est marquée "modifiée" pour la synchro que si l'équipage change vraiment.)
 *
 * @param {{driverId:number, rounds:number[]|null}[]} crew rounds = manches disputées (null = toutes)
 */
async function setCrew(db, entryId, crew) {
  const driverIds = crew.map((member) => member.driverId);
  await db.query(
    'DELETE FROM entry_drivers WHERE entry_id = $1 AND NOT (driver_id = ANY ($2))',
    [entryId, driverIds],
  );

  for (const member of crew) {
    await db.query(
      `INSERT INTO entry_drivers (entry_id, driver_id, rounds) VALUES ($1, $2, $3)
       ON CONFLICT (entry_id, driver_id) DO UPDATE SET rounds = EXCLUDED.rounds
       WHERE entry_drivers.rounds IS DISTINCT FROM EXCLUDED.rounds`,
      [entryId, member.driverId, member.rounds ?? null],
    );
  }
}

/** Course, identifiée par (saison, numéro de manche). */
function upsertRace(db, race) {
  return upsert(db, 'races', {
    season_id: race.seasonId,
    round: race.round,
    name: race.name,
    circuit: race.circuit ?? null,
    country: race.country ?? null,
    start_at: race.startAt,
  }, ['season_id', 'round']);
}

/**
 * Met à jour les sessions importées d'une course (identifiées par leur ref : "FP1", "Q", "R"…).
 * Une session importée qui a disparu de la source est supprimée.
 * Les sessions saisies à la main par un admin (ref vide) ne sont jamais touchées.
 *
 * @returns {Promise<Record<string, number>>} ref -> id de session, ex. { Q: 12, R: 13 }
 */
async function syncSessions(db, raceId, sessions) {
  const ids = {};
  for (const session of sessions) {
    ids[session.ref] = await upsert(db, 'sessions', {
      race_id: raceId,
      ref: session.ref,
      type: session.type,
      start_at: session.startAt,
    }, ['race_id', 'ref']);
  }

  const keptRefs = Object.keys(ids);
  await db.query(
    'DELETE FROM sessions WHERE race_id = $1 AND ref IS NOT NULL AND NOT (ref = ANY ($2))',
    [raceId, keptRefs],
  );
  return ids;
}

/**
 * Remplace les résultats d'une session par ceux fournis :
 * ajoute ou met à jour chaque ligne, puis supprime les voitures qui ne sont plus dans la liste.
 *
 * @param {{entryId:number, teamId?:number|null, position?:number|null, classPosition?:number|null, points?:number, status?:string}[]} rows
 */
async function syncResults(db, sessionId, rows) {
  for (const row of rows) {
    await upsert(db, 'results', {
      session_id: sessionId,
      entry_id: row.entryId,
      team_id: row.teamId ?? null,
      position: row.position ?? null,
      class_position: row.classPosition ?? null,
      points: row.points ?? 0,
      status: row.status ?? 'FINISHED',
    }, ['session_id', 'entry_id']);
  }

  const keptEntryIds = rows.map((row) => row.entryId);
  await db.query(
    'DELETE FROM results WHERE session_id = $1 AND NOT (entry_id = ANY ($2))',
    [sessionId, keptEntryIds],
  );
}

module.exports = {
  seriesId, ensureSeason, categoryIds, upsertTeam, upsertDriver, upsertEntry, setCrew, upsertRace, syncSessions, syncResults,
};
