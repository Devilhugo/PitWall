/**
 * Importe les données réelles en base. Relançable à volonté (upserts) : les pronostics sont conservés.
 * Usage : npm run import:f1 [-- 2026]   |   npm run import:wec [-- 2026]   |   npm run import:all
 */
const { pool } = require('../src/config/db');
const { runImport, SERIES } = require('../src/services/import.service');

async function main() {
  const [target = 'all', yearArg] = process.argv.slice(2);
  const year = Number(yearArg) || new Date().getFullYear();
  const series = target === 'all' ? SERIES : [target];
  if (!series.every((s) => SERIES.includes(s))) throw new Error(`Cible inconnue : ${target} (f1, wec ou all)`);

  for (const s of series) {
    console.log(`→ Import ${s.toUpperCase()} ${year}…`);
    const summary = await runImport(s, year, { trigger: 'manual' });
    console.log(`✔ ${summary.races} courses, ${summary.teams} équipes, ${summary.drivers} pilotes, `
      + `${summary.results} résultats, ${summary.predictionsScored} pronostics recalculés`);
  }
}

main()
  .catch((err) => { console.error('✘ Échec de l\'import :', err.message); process.exitCode = 1; })
  .finally(() => pool.end());
