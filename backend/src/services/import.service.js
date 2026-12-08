/**
 * import.service.js — point d'entrée UNIQUE pour importer une saison (F1 ou WEC).
 *
 * Il est appelé par :
 *  - le script `npm run import:f1` / `import:wec` (scripts/import.js) ;
 *  - la route admin POST /admin/import/:series ;
 *  - la mise à jour automatique (auto-refresh.service.js).
 *
 * Chaque import est noté dans la table import_runs (date, durée, résumé ou message d'erreur).
 */
const { query } = require('../config/db');
const { importF1Season } = require('./f1-import.service');
const { importWecSeason } = require('./wec-import.service');
const { buildWecData, writeWecData } = require('./wec-source.service');

// Quelle fonction importe quel championnat
const IMPORTERS = {
  f1: importF1Season,
  wec: importWecSeason,
};

/**
 * Importe une saison et note le résultat dans import_runs.
 *
 * @param {'f1'|'wec'} series championnat
 * @param {number} year saison
 * @param {object} [options]
 * @param {boolean} [options.fetchSource] WEC seulement : re-télécharger d'abord les données
 *        sur fiawec.com et Wikipedia (sinon on utilise le fichier db/data/wec-<année>.json existant)
 * @param {string} [options.trigger] qui a lancé l'import : 'manual', 'admin' ou 'auto'
 * @returns {Promise<object>} résumé (nombre de courses, pilotes, résultats…)
 */
async function runImport(series, year, options = {}) {
  const fetchSource = options.fetchSource || false;
  const trigger = options.trigger || 'manual';

  const importer = IMPORTERS[series];
  if (!importer) {
    throw new Error(`Championnat inconnu : ${series}`);
  }

  const startedAt = Date.now();
  try {
    if (series === 'wec' && fetchSource) {
      const built = await buildWecData(year);
      writeWecData(built.data);
    }

    const summary = await importer(year);

    await query(
      'INSERT INTO import_runs (series, year, trigger, duration_ms, summary) VALUES ($1, $2, $3, $4, $5)',
      [series, year, trigger, Date.now() - startedAt, summary],
    );
    return summary;
  } catch (err) {
    // On note l'échec. Si même cette écriture échoue, on l'ignore : l'erreur importante est `err`.
    try {
      await query(
        'INSERT INTO import_runs (series, year, trigger, duration_ms, error) VALUES ($1, $2, $3, $4, $5)',
        [series, year, trigger, Date.now() - startedAt, err.message.slice(0, 500)],
      );
    } catch {
      // ignoré volontairement
    }
    throw err;
  }
}

// Liste des championnats disponibles : ['f1', 'wec']
const SERIES = Object.keys(IMPORTERS);

module.exports = { runImport, SERIES };
