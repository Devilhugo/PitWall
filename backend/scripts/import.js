/**
 * import.js — importe les données réelles en base.
 *
 * Usage :
 *   npm run import:f1  [-- 2026]   → saison F1 depuis l'API Jolpica
 *   npm run import:wec [-- 2026]   → saison WEC depuis db/data/wec-2026.json
 *   npm run import:all             → les deux
 *
 * On peut le relancer autant de fois qu'on veut : rien n'est dupliqué et les pronostics sont conservés.
 */
const { pool } = require('../src/config/db');
const { runImport, SERIES } = require('../src/services/import.service');

async function main() {
  // process.argv = ['node', 'import.js', 'f1', '2026'] → target = 'f1', yearArg = '2026'
  const target = process.argv[2] || 'all';
  const yearArg = process.argv[3];
  const year = Number(yearArg) || new Date().getFullYear();

  const seriesList = target === 'all' ? SERIES : [target];
  for (const series of seriesList) {
    if (!SERIES.includes(series)) {
      throw new Error(`Cible inconnue : ${target} (f1, wec ou all)`);
    }
  }

  for (const series of seriesList) {
    console.log(`→ Import ${series.toUpperCase()} ${year}…`);
    const summary = await runImport(series, year, { trigger: 'manual' });
    console.log(`✔ ${summary.races} courses, ${summary.teams} équipes, ${summary.drivers} pilotes, `
      + `${summary.results} résultats, ${summary.predictionsScored} pronostics recalculés`);
  }
}

main()
  .catch((err) => {
    console.error('✘ Échec de l\'import :', err.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end()); // ferme les connexions pour que le script se termine
