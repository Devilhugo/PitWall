/**
 * Import WEC à partir d'un fichier db/data/wec-<année>.json (produit par scripts/fetch-wec.js).
 * Même principe que l'import F1 : upserts idempotents, puis recalcul des pronostics.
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
    const categories = await catalog.categoryIds(db, 'wec');

    const teamIds = new Map();
    for (const t of data.teams) teamIds.set(t.ref, await catalog.upsertTeam(db, { seriesId, ...t }));
    const driverIds = new Map();
    for (const d of data.drivers) driverIds.set(d.ref, await catalog.upsertDriver(db, d));

    const entryIds = new Map();
    for (const e of data.entries) {
      const entryId = await catalog.upsertEntry(db, {
        seasonId, carNumber: e.carNumber, teamId: teamIds.get(e.team), categoryId: categories[e.category], carModel: e.carModel,
      });
      await catalog.setCrew(db, entryId, e.crew.map((c) => ({ driverId: driverIds.get(c.driver), rounds: c.rounds })));
      entryIds.set(e.carNumber, entryId);
    }

    let resultCount = 0;
    let scored = 0;
    for (const race of data.races) {
      const raceId = await catalog.upsertRace(db, { seasonId, ...race });
      const sessionIds = await catalog.syncSessions(db, raceId, race.sessions);
      for (const [ref, rows] of Object.entries(race.results)) {
        // Pas encore de résultats (course à venir) : on ne touche pas à une éventuelle saisie admin.
        if (!rows.length || !sessionIds[ref]) continue;
        await catalog.syncResults(db, sessionIds[ref], rows.map((r) => ({ ...r, entryId: entryIds.get(r.carNumber) })));
        resultCount += rows.length;
      }
      if (race.results.R?.length) scored += await recomputeRaceScores(raceId, db);
    }

    await applyCarMedia(db, 'wec', seasonId, data.season);
    return {
      series: 'wec', year: data.season, races: data.races.length, drivers: driverIds.size, teams: teamIds.size,
      results: resultCount, predictionsScored: scored,
    };
  });
}

module.exports = { importWecSeason };
