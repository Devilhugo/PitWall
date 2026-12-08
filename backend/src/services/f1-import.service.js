/**
 * f1-import.service.js — importe une saison de F1 depuis l'API publique Jolpica-F1 (successeur d'Ergast) :
 * calendrier, sessions, pilotes, écuries, résultats (course, sprint, qualifications).
 * Les couleurs des écuries viennent d'OpenF1 (on n'utilise pas les logos, protégés par le droit d'auteur).
 *
 * L'app mobile ne parle jamais à Jolpica : c'est notre serveur qui récupère les données et les range en base.
 * On peut relancer l'import autant de fois qu'on veut (après chaque Grand Prix par exemple).
 *
 * Étapes :
 *  1. télécharger le calendrier, les résultats de course, de qualifications et de sprint ;
 *  2. enregistrer les écuries, les pilotes et les voitures (une voiture = un numéro) ;
 *  3. enregistrer chaque course, ses sessions et ses résultats ;
 *  4. recalculer les scores des pronostics des courses courues.
 */
const { withTransaction } = require('../config/db');
const catalog = require('./catalog.service');
const { recomputeRaceScores } = require('./scoring.service');
const { applyCarMedia } = require('./car-media.service');
const { frenchCountry } = require('../utils/countries');
const { sleep, getJson } = require('../utils/http');

const JOLPICA = 'https://api.jolpi.ca/ergast/f1';
const OPENF1 = 'https://api.openf1.org/v1';
const PAGE_SIZE = 100; // nombre maximum de lignes par page autorisé par Jolpica
const REQUEST_DELAY_MS = 300; // Jolpica limite à environ 4 requêtes par seconde

// Couleurs de secours si OpenF1 ne répond pas (clé = identifiant Jolpica de l'écurie)
const FALLBACK_COLORS = {
  mclaren: '#FF8000',
  ferrari: '#E8002D',
  mercedes: '#27F4D2',
  red_bull: '#3671C6',
  aston_martin: '#229971',
  alpine: '#0093CC',
  williams: '#64C4FF',
  rb: '#6692FF',
  haas: '#B6BABD',
  sauber: '#52E252',
  audi: '#BB0A30',
  cadillac: '#AAAAAD',
};

// Sessions du week-end : [champ dans Jolpica, ref chez nous, type chez nous].
// La ref ("FP1", "Q"…) ne change jamais d'un import à l'autre : elle sert à retrouver la session.
const SESSION_FIELDS = [
  ['FirstPractice', 'FP1', 'PRACTICE'],
  ['SecondPractice', 'FP2', 'PRACTICE'],
  ['ThirdPractice', 'FP3', 'PRACTICE'],
  ['SprintQualifying', 'SQ', 'SPRINT_QUALIFYING'],
  ['SprintShootout', 'SQ', 'SPRINT_QUALIFYING'], // ancien nom utilisé en 2023
  ['Sprint', 'S', 'SPRINT'],
  ['Qualifying', 'Q', 'QUALIFYING'],
];

// Statut d'une voiture non classée : lettre Jolpica (positionText) -> notre statut
const STATUS = { R: 'RET', D: 'DSQ', E: 'EXCLUDED', W: 'DNS', F: 'DNQ', N: 'NC' };

/**
 * Lit toutes les pages d'un endpoint Jolpica (ex. "2026/results") et renvoie la liste des courses.
 * Les résultats d'une même course peuvent être coupés sur deux pages : on les recolle.
 *
 * @param {string} path chemin Jolpica
 * @param {string} [resultsKey] nom du tableau de résultats à recoller ("Results", "QualifyingResults"…)
 */
async function fetchAllRaces(path, resultsKey) {
  const racesByRound = new Map();
  let offset = 0;
  let total = Infinity; // inconnu avant la première page

  while (offset < total) {
    const page = await getJson(`${JOLPICA}/${path}/?limit=${PAGE_SIZE}&offset=${offset}`);
    total = Number(page.MRData.total);
    offset += PAGE_SIZE;

    for (const race of page.MRData.RaceTable.Races) {
      const alreadySeen = racesByRound.get(race.round);
      if (alreadySeen && resultsKey) {
        alreadySeen[resultsKey].push(...race[resultsKey]); // suite de la même course
      } else {
        racesByRound.set(race.round, race);
      }
    }

    if (offset < total) {
      await sleep(REQUEST_DELAY_MS); // on ménage l'API entre deux pages
    }
  }
  return [...racesByRound.values()];
}

/** Couleur de chaque pilote (clé : code à 3 lettres, ex. "VER") d'après OpenF1. */
async function fetchDriverColors() {
  const colors = new Map();
  try {
    const drivers = await getJson(`${OPENF1}/drivers?session_key=latest`);
    for (const driver of drivers) {
      if (driver.team_colour) {
        colors.set(driver.name_acronym, `#${driver.team_colour.toUpperCase()}`);
      }
    }
  } catch (err) {
    console.warn(`OpenF1 indisponible (${err.message}) : couleurs par défaut utilisées`);
  }
  return colors;
}

/** Date + heure Jolpica → texte ISO. Sans heure connue, on met midi. */
function toIso(slot) {
  const time = slot.time ?? '12:00:00Z';
  return `${slot.date}T${time}`;
}

/** Convertit une ligne de résultat Jolpica en ligne pour notre base. */
function resultRow(row, entryIds, teamIds) {
  // Les qualifications n'ont pas de positionText : tout le monde y est classé.
  const classified = row.positionText === undefined || /^\d+$/.test(row.positionText);

  let status = 'FINISHED';
  if (!classified) {
    status = STATUS[row.positionText] ?? String(row.status ?? 'NC').slice(0, 30);
  }

  return {
    entryId: entryIds.get(row.number),
    teamId: teamIds.get(row.Constructor.constructorId),
    position: Number(row.position) || null,
    points: Number(row.points ?? 0),
    status,
  };
}

/** Course → Map(manche → lignes de résultats). Ex. byRound(races, 'Results'). */
function resultsByRound(races, key) {
  const map = new Map();
  for (const race of races) {
    map.set(race.round, race[key]);
  }
  return map;
}

/**
 * Importe une saison complète de F1.
 * @returns {Promise<object>} résumé : nombre de courses, pilotes, écuries, résultats, pronostics recalculés
 */
async function importF1Season(year) {
  // --- 1. Téléchargements (une pause entre chaque pour respecter la limite de Jolpica) ---
  const calendar = await fetchAllRaces(`${year}/races`);
  if (calendar.length === 0) {
    throw new Error(`Aucune course F1 trouvée pour ${year}`);
  }
  await sleep(REQUEST_DELAY_MS);
  const races = await fetchAllRaces(`${year}/results`, 'Results');
  await sleep(REQUEST_DELAY_MS);
  const qualifying = await fetchAllRaces(`${year}/qualifying`, 'QualifyingResults');
  await sleep(REQUEST_DELAY_MS);
  const sprints = await fetchAllRaces(`${year}/sprint`, 'SprintResults');
  const colors = await fetchDriverColors();

  // Toutes les lignes de résultats de la saison, triées par manche.
  // On les parcourt dans l'ordre : la DERNIÈRE fois qu'un numéro apparaît fixe son écurie et son pilote
  // (utile si un pilote est remplacé ou change d'écurie en cours de saison).
  const allRows = [];
  for (const race of races) {
    for (const row of race.Results) allRows.push({ round: Number(race.round), row });
  }
  for (const race of qualifying) {
    for (const row of race.QualifyingResults) allRows.push({ round: Number(race.round), row });
  }
  for (const race of sprints) {
    for (const row of race.SprintResults) allRows.push({ round: Number(race.round), row });
  }
  allRows.sort((a, b) => a.round - b.round);

  // --- 2 à 4. Écriture en base, en une seule transaction (tout ou rien) ---
  return withTransaction(async (db) => {
    const seriesId = await catalog.seriesId(db, 'f1');
    const seasonId = await catalog.ensureSeason(db, 'f1', year);

    // Écuries et pilotes
    const teamIds = new Map(); // id Jolpica de l'écurie -> notre id
    const driverIds = new Map(); // id Jolpica du pilote -> notre id
    const cars = new Map(); // numéro de voiture -> { constructorId, driverId }

    for (const { row } of allRows) {
      const constructor = row.Constructor;
      const driver = row.Driver;

      if (!teamIds.has(constructor.constructorId)) {
        const teamId = await catalog.upsertTeam(db, {
          seriesId,
          ref: constructor.constructorId,
          name: constructor.name,
          nationality: frenchCountry(constructor.nationality),
          color: colors.get(driver.code) ?? FALLBACK_COLORS[constructor.constructorId],
        });
        teamIds.set(constructor.constructorId, teamId);
      }

      if (!driverIds.has(driver.driverId)) {
        const driverId = await catalog.upsertDriver(db, {
          ref: `f1:${driver.driverId}`,
          firstName: driver.givenName,
          lastName: driver.familyName,
          code: driver.code,
          nationality: frenchCountry(driver.nationality),
          birthDate: driver.dateOfBirth,
        });
        driverIds.set(driver.driverId, driverId);
      }

      cars.set(row.number, { constructorId: constructor.constructorId, driverId: driver.driverId });
    }

    // Voitures (en F1 : un numéro = un pilote, pour toute la saison)
    const entryIds = new Map(); // numéro -> id d'engagement
    for (const [number, car] of cars) {
      const entryId = await catalog.upsertEntry(db, {
        seasonId,
        carNumber: number,
        teamId: teamIds.get(car.constructorId),
      });
      await catalog.setCrew(db, entryId, [{ driverId: driverIds.get(car.driverId), rounds: null }]);
      entryIds.set(number, entryId);
    }

    // Courses, sessions et résultats
    const raceResults = resultsByRound(races, 'Results');
    const qualiResults = resultsByRound(qualifying, 'QualifyingResults');
    const sprintResults = resultsByRound(sprints, 'SprintResults');

    let resultCount = 0;
    let scored = 0;
    for (const race of calendar) {
      const raceId = await catalog.upsertRace(db, {
        seasonId,
        round: Number(race.round),
        name: race.raceName,
        circuit: race.Circuit.circuitName,
        country: frenchCountry(race.Circuit.Location.country),
        startAt: toIso(race),
      });

      // Sessions présentes ce week-end (les week-ends sprint n'ont pas de FP2/FP3, etc.) + la course
      const sessions = [];
      for (const [field, ref, type] of SESSION_FIELDS) {
        if (race[field]) {
          sessions.push({ ref, type, startAt: toIso(race[field]) });
        }
      }
      sessions.push({ ref: 'R', type: 'RACE', startAt: toIso(race) });
      const sessionIds = await catalog.syncSessions(db, raceId, sessions);

      // Résultats de la course (R), des qualifications (Q) et du sprint (S), s'ils existent déjà
      const resultSources = [['R', raceResults], ['Q', qualiResults], ['S', sprintResults]];
      for (const [ref, source] of resultSources) {
        const rows = source.get(race.round);
        if (!rows || !sessionIds[ref]) continue;
        const ourRows = rows.map((row) => resultRow(row, entryIds, teamIds));
        await catalog.syncResults(db, sessionIds[ref], ourRows);
        resultCount += rows.length;
      }

      if (raceResults.has(race.round)) {
        scored += await recomputeRaceScores(raceId, db);
      }
    }

    // Photos des voitures (si le fichier db/data/cars-<année>.json existe)
    await applyCarMedia(db, 'f1', seasonId, year);

    return {
      series: 'f1',
      year,
      races: calendar.length,
      drivers: driverIds.size,
      teams: teamIds.size,
      results: resultCount,
      predictionsScored: scored,
    };
  });
}

module.exports = { importF1Season };
