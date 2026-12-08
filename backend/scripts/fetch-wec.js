/**
 * fetch-wec.js — régénère db/data/wec-<année>.json depuis fiawec.com et Wikipedia.
 * (Le détail du fonctionnement est dans src/services/wec-source.service.js.)
 *
 * Usage : npm run fetch:wec [-- 2026]
 * Ensuite : npm run import:wec pour charger le fichier en base.
 */
const path = require('path');
const { buildWecData, writeWecData } = require('../src/services/wec-source.service');

async function main() {
  const year = Number(process.argv[2]) || new Date().getFullYear();
  console.log(`→ WEC ${year} : Wikipedia (engagés, résultats) + fiawec.com (horaires officiels)`);

  const { data, mismatches } = await buildWecData(year);

  // Contrôle qualité : nos points recalculés doivent égaler les totaux publiés.
  // Un écart vient en général d'une pénalité propre à un pilote, ou d'une erreur de la source.
  if (mismatches.length > 0) {
    console.warn(`  ⚠ ${mismatches.length} écart(s) de points avec les totaux publiés :\n    ${mismatches.join('\n    ')}`);
  } else {
    console.log('  ✔ points recalculés identiques aux totaux publiés');
  }

  const file = writeWecData(data);
  const racesWithResults = data.races.filter((race) => race.results.R.length > 0).length;
  console.log(`✔ ${path.relative(process.cwd(), file)} : ${data.races.length} manches (${racesWithResults} avec résultats), `
    + `${data.entries.length} voitures, ${data.drivers.length} pilotes`);
}

main().catch((err) => {
  console.error('✘ Échec :', err.message);
  process.exitCode = 1;
});
