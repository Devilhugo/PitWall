/**
 * Point d'entrée unique des imports (script, route admin, actualisation automatique),
 * avec journal en base (table import_runs) : date, durée, résumé ou erreur.
 */
const { query } = require('../config/db');
const { importF1Season } = require('./f1-import.service');
const { importWecSeason } = require('./wec-import.service');
const { buildWecData, writeWecData } = require('./wec-source.service');

const IMPORTERS = { f1: importF1Season, wec: importWecSeason };

/**
 * @param {'f1'|'wec'} series
 * @param {number} year
 * @param {{fetchSource?: boolean, trigger?: string}} options
 *   fetchSource (WEC) : régénère d'abord db/data/wec-<année>.json depuis fiawec.com et Wikipedia.
 */
async function runImport(series, year, { fetchSource = false, trigger = 'manual' } = {}) {
  const importer = IMPORTERS[series];
  if (!importer) throw new Error(`Championnat inconnu : ${series}`);
  const started = Date.now();
  try {
    if (series === 'wec' && fetchSource) writeWecData((await buildWecData(year)).data);
    const summary = await importer(year);
    await query(
      'INSERT INTO import_runs (series, year, trigger, duration_ms, summary) VALUES ($1, $2, $3, $4, $5)',
      [series, year, trigger, Date.now() - started, summary],
    );
    return summary;
  } catch (err) {
    await query(
      'INSERT INTO import_runs (series, year, trigger, duration_ms, error) VALUES ($1, $2, $3, $4, $5)',
      [series, year, trigger, Date.now() - started, err.message.slice(0, 500)],
    ).catch(() => {}); // le journal ne doit pas masquer l'erreur d'origine
    throw err;
  }
}

module.exports = { runImport, SERIES: Object.keys(IMPORTERS) };
