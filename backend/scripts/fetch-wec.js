/**
 * Régénère db/data/wec-<année>.json depuis fiawec.com et Wikipedia (voir src/services/wec-source.service.js).
 * Usage : npm run fetch:wec [-- 2026]
 */
const path = require('path');
const { buildWecData, writeWecData } = require('../src/services/wec-source.service');

async function main() {
  const year = Number(process.argv[2]) || new Date().getFullYear();
  console.log(`→ WEC ${year} : Wikipedia (engagés, résultats) + fiawec.com (horaires officiels)`);
  const { data, mismatches } = await buildWecData(year);

  // Un écart restant vient en général d'une pénalité propre à un pilote, ou d'une incohérence de la source.
  if (mismatches.length) console.warn(`  ⚠ ${mismatches.length} écart(s) de points avec les totaux publiés :\n    ${mismatches.join('\n    ')}`);
  else console.log('  ✔ points recalculés identiques aux totaux publiés');

  const file = writeWecData(data);
  const done = data.races.filter((r) => r.results.R.length).length;
  console.log(`✔ ${path.relative(process.cwd(), file)} : ${data.races.length} manches (${done} avec résultats), `
    + `${data.entries.length} voitures, ${data.drivers.length} pilotes`);
}

main().catch((err) => { console.error('✘ Échec :', err.message); process.exitCode = 1; });
