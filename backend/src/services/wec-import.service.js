/**
 * wec-import.service.js — importe une saison WEC à partir du fichier db/data/wec-<année>.json.
 *
 * Ce fichier est fabriqué par `npm run fetch:wec` (voir wec-source.service.js), car le WEC n'a pas d'API.
 * Même principe que l'import F1 : on peut le relancer sans risque, puis les pronostics sont recalculés.
 */
const { withTransaction } = require('../config/db');
const catalog = require('./catalog.service');
const { recomputeRaceScores } = require('./scoring.service');
const { applyCarMedia } = require('./car-media.service');
const { readWecData } = require('./wec-source.service');

async function importWecSeason(year) {
  const data = readWecData(year);

  return withTransaction(async (db) => {
    const seriesId = await catalog.seriesId(db, 'wec');
    const seasonId = await catalog.ensureSeason(db, 'wec', data.season);
    const categories = await catalog.categoryIds(db, 'wec'); // { HYPERCAR: id, LMGT3: id }

    // Équipes : ref -> id
    const teamIds = new Map();
    for (const team of data.teams) {
      const id = await catalog.upsertTeam(db, { seriesId, ...team });
      teamIds.set(team.ref, id);
    }

    // Pilotes : ref -> id
    const driverIds = new Map();
    for (const driver of data.drivers) {
      const id = await catalog.upsertDriver(db, driver);
      driverIds.set(driver.ref, id);
    }

    // Voitures et équipages : numéro -> id
    const entryIds = new Map();
    for (const entry of data.entries) {
      const entryId = await catalog.upsertEntry(db, {
        seasonId,
        carNumber: entry.carNumber,
        teamId: teamIds.get(entry.team),
        categoryId: categories[entry.category],
        carModel: entry.carModel,
      });
      const crew = entry.crew.map((member) => ({ driverId: driverIds.get(member.driver), rounds: member.rounds }));
      await catalog.setCrew(db, entryId, crew);
      entryIds.set(entry.carNumber, entryId);
    }

    // Courses, sessions et résultats
    let resultCount = 0;
    let scored = 0;
    for (const race of data.races) {
      const raceId = await catalog.upsertRace(db, { seasonId, ...race });
      const sessionIds = await catalog.syncSessions(db, raceId, race.sessions);

      // race.results = { R: [...], HP: [...] } (une liste par session)
      for (const [ref, rows] of Object.entries(race.results)) {
        // Course pas encore courue : on ne touche pas aux résultats (un admin a peut-être saisi quelque chose).
        if (rows.length === 0 || !sessionIds[ref]) continue;
        const ourRows = rows.map((row) => ({ ...row, entryId: entryIds.get(row.carNumber) }));
        await catalog.syncResults(db, sessionIds[ref], ourRows);
        resultCount += rows.length;
      }

      if (race.results.R && race.results.R.length > 0) {
        scored += await recomputeRaceScores(raceId, db);
      }
    }

    await applyCarMedia(db, 'wec', seasonId, data.season);

    return {
      series: 'wec',
      year: data.season,
      races: data.races.length,
      drivers: driverIds.size,
      teams: teamIds.size,
      results: resultCount,
      predictionsScored: scored,
    };
  });
}

module.exports = { importWecSeason };
