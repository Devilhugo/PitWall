/**
 * Import F1 depuis l'API publique Jolpica-F1 (successeur d'Ergast) : calendrier, sessions,
 * pilotes, écuries, résultats (course, sprint, qualifications).
 * Les couleurs d'écurie viennent d'OpenF1 (pas de logos : ils sont protégés par le droit d'auteur).
 *
 * Le back joue le rôle d'agrégateur : l'app mobile ne parle qu'à notre API, jamais à Jolpica.
 * L'import est idempotent (upserts) : on peut le relancer après chaque Grand Prix.
 */
const { withTransaction } = require('../config/db');
const catalog = require('./catalog.service');
const { recomputeRaceScores } = require('./scoring.service');
const { applyCarMedia } = require('./car-media.service');
const { frenchCountry } = require('../utils/countries');

const JOLPICA = 'https://api.jolpi.ca/ergast/f1';
const OPENF1 = 'https://api.openf1.org/v1';
const PAGE_SIZE = 100; // maximum autorisé par Jolpica
const REQUEST_DELAY_MS = 300; // Jolpica limite à ~4 requêtes/s

// Couleurs de secours si OpenF1 est indisponible.
const FALLBACK_COLORS = {
  mclaren: '#FF8000', ferrari: '#E8002D', mercedes: '#27F4D2', red_bull: '#3671C6', aston_martin: '#229971',
  alpine: '#0093CC', williams: '#64C4FF', rb: '#6692FF', haas: '#B6BABD', sauber: '#52E252', audi: '#BB0A30', cadillac: '#AAAAAD',
};

// Champ Jolpica -> session PitWall. La clé `ref` reste stable d'un import à l'autre.
const SESSION_FIELDS = [
  ['FirstPractice', 'FP1', 'PRACTICE'],
  ['SecondPractice', 'FP2', 'PRACTICE'],
  ['ThirdPractice', 'FP3', 'PRACTICE'],
  ['SprintQualifying', 'SQ', 'SPRINT_QUALIFYING'],
  ['SprintShootout', 'SQ', 'SPRINT_QUALIFYING'], // ancien nom (2023)
  ['Sprint', 'S', 'SPRINT'],
  ['Qualifying', 'Q', 'QUALIFYING'],
];

// positionText Jolpica -> statut PitWall (une valeur numérique = classé).
const STATUS = { R: 'RET', D: 'DSQ', E: 'EXCLUDED', W: 'DNS', F: 'DNQ', N: 'NC' };

const sleep = (ms) => new Promise((resolve) => { setTimeout(resolve, ms); });

async function getJson(url) {
  const res = await fetch(url, { headers: { 'User-Agent': 'PitWall (projet étudiant)' } });
  if (!res.ok) throw new Error(`${url} → HTTP ${res.status}`);
  return res.json();
}

/** Lit toutes les pages d'un endpoint Jolpica et fusionne les courses (une course peut être à cheval sur 2 pages). */
async function fetchAllRaces(path, resultsKey) {
  const byRound = new Map();
  let offset = 0;
  let total = Infinity;
  while (offset < total) {
    const { MRData } = await getJson(`${JOLPICA}/${path}/?limit=${PAGE_SIZE}&offset=${offset}`);
    total = Number(MRData.total);
    offset += PAGE_SIZE;
    for (const race of MRData.RaceTable.Races) {
      const known = byRound.get(race.round);
      if (known && resultsKey) known[resultsKey].push(...race[resultsKey]);
      else byRound.set(race.round, race);
    }
    if (offset < total) await sleep(REQUEST_DELAY_MS);
  }
  return [...byRound.values()];
}

/** Couleur de chaque pilote (par code à 3 lettres) d'après la dernière session OpenF1. */
async function fetchDriverColors() {
  try {
    const drivers = await getJson(`${OPENF1}/drivers?session_key=latest`);
    return new Map(drivers.filter((d) => d.team_colour).map((d) => [d.name_acronym, `#${d.team_colour.toUpperCase()}`]));
  } catch (err) {
    console.warn(`OpenF1 indisponible (${err.message}) : couleurs par défaut utilisées`);
    return new Map();
  }
}

const toIso = (slot) => `${slot.date}T${slot.time ?? '12:00:00Z'}`;

function resultRow(row, entryIds, teamIds) {
  // Les qualifications n'ont pas de positionText : tous les pilotes y sont classés.
  const classified = row.positionText === undefined || /^\d+$/.test(row.positionText);
  return {
    entryId: entryIds.get(row.number),
    teamId: teamIds.get(row.Constructor.constructorId),
    position: Number(row.position) || null,
    points: Number(row.points ?? 0),
    status: classified ? 'FINISHED' : (STATUS[row.positionText] ?? String(row.status ?? 'NC').slice(0, 30)),
  };
}

/**
 * Importe une saison complète.
 * @returns {Promise<object>} résumé (nombre de courses, pilotes, résultats, pronostics recalculés)
 */
async function importF1Season(year) {
  const calendar = await fetchAllRaces(`${year}/races`);
  if (calendar.length === 0) throw new Error(`Aucune course F1 trouvée pour ${year}`);
  await sleep(REQUEST_DELAY_MS);
  const races = await fetchAllRaces(`${year}/results`, 'Results');
  await sleep(REQUEST_DELAY_MS);
  const qualifying = await fetchAllRaces(`${year}/qualifying`, 'QualifyingResults');
  await sleep(REQUEST_DELAY_MS);
  const sprints = await fetchAllRaces(`${year}/sprint`, 'SprintResults');
  const colors = await fetchDriverColors();

  // Toutes les lignes de résultat, dans l'ordre des manches : la DERNIÈRE apparition d'un numéro
  // fixe son écurie (gère un pilote remplacé ou transféré en cours de saison).
  const allRows = [
    ...races.flatMap((r) => r.Results.map((row) => ({ round: Number(r.round), row }))),
    ...qualifying.flatMap((r) => r.QualifyingResults.map((row) => ({ round: Number(r.round), row }))),
    ...sprints.flatMap((r) => r.SprintResults.map((row) => ({ round: Number(r.round), row }))),
  ].sort((a, b) => a.round - b.round);

  return withTransaction(async (db) => {
    const seriesId = await catalog.seriesId(db, 'f1');
    const seasonId = await catalog.ensureSeason(db, 'f1', year);

    const teamIds = new Map();
    const driverIds = new Map();
    const cars = new Map(); // numéro -> { constructorId, driverId }
    for (const { row } of allRows) {
      const { Constructor: c, Driver: d } = row;
      if (!teamIds.has(c.constructorId)) {
        teamIds.set(c.constructorId, await catalog.upsertTeam(db, {
          seriesId, ref: c.constructorId, name: c.name, nationality: frenchCountry(c.nationality),
          color: colors.get(d.code) ?? FALLBACK_COLORS[c.constructorId],
        }));
      }
      if (!driverIds.has(d.driverId)) {
        driverIds.set(d.driverId, await catalog.upsertDriver(db, {
          ref: `f1:${d.driverId}`, firstName: d.givenName, lastName: d.familyName, code: d.code,
          nationality: frenchCountry(d.nationality), birthDate: d.dateOfBirth,
        }));
      }
      cars.set(row.number, { constructorId: c.constructorId, driverId: d.driverId });
    }

    const entryIds = new Map();
    for (const [number, car] of cars) {
      const entryId = await catalog.upsertEntry(db, { seasonId, carNumber: number, teamId: teamIds.get(car.constructorId) });
      await catalog.setCrew(db, entryId, [{ driverId: driverIds.get(car.driverId), rounds: null }]);
      entryIds.set(number, entryId);
    }

    const resultsByRound = (list, key) => new Map(list.map((r) => [r.round, r[key]]));
    const raceResults = resultsByRound(races, 'Results');
    const qualiResults = resultsByRound(qualifying, 'QualifyingResults');
    const sprintResults = resultsByRound(sprints, 'SprintResults');

    let resultCount = 0;
    let scored = 0;
    for (const race of calendar) {
      const raceId = await catalog.upsertRace(db, {
        seasonId, round: Number(race.round), name: race.raceName, circuit: race.Circuit.circuitName,
        country: frenchCountry(race.Circuit.Location.country), startAt: toIso(race),
      });
      const sessions = SESSION_FIELDS.filter(([field]) => race[field])
        .map(([field, ref, type]) => ({ ref, type, startAt: toIso(race[field]) }));
      sessions.push({ ref: 'R', type: 'RACE', startAt: toIso(race) });
      const sessionIds = await catalog.syncSessions(db, raceId, sessions);

      const imports = [['R', raceResults], ['Q', qualiResults], ['S', sprintResults]];
      for (const [ref, source] of imports) {
        const rows = source.get(race.round);
        if (!rows || !sessionIds[ref]) continue;
        await catalog.syncResults(db, sessionIds[ref], rows.map((row) => resultRow(row, entryIds, teamIds)));
        resultCount += rows.length;
      }
      if (raceResults.has(race.round)) scored += await recomputeRaceScores(raceId, db);
    }

    await applyCarMedia(db, 'f1', seasonId, year);
    return {
      series: 'f1', year, races: calendar.length, drivers: driverIds.size, teams: teamIds.size,
      results: resultCount, predictionsScored: scored,
    };
  });
}

module.exports = { importF1Season };
