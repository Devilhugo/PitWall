/**
 * Cherche une photo libre (Wikimedia Commons) pour chaque voiture engagée, télécharge les miniatures
 * dans public/cars/ et écrit db/data/cars-<année>.json, puis applique le tout en base.
 * À lancer après les imports (il lit les engagements en base).
 * Usage : npm run fetch:images [-- 2026] [--refresh]   (--refresh : rechercher à nouveau toutes les photos)
 */
const path = require('path');
const { pool, withTransaction } = require('../src/config/db');
const { buildCarMedia, writeCarMedia, applyCarMedia } = require('../src/services/car-media.service');

async function main() {
  const year = Number(process.argv.find((a) => /^\d{4}$/.test(a))) || new Date().getFullYear();
  const refresh = process.argv.includes('--refresh');
  console.log(`→ Photos des voitures ${year} (Wikimedia Commons)…`);
  const { data, missing } = await buildCarMedia(pool, year, { refresh });
  const file = writeCarMedia(data);
  const found = ['f1', 'wec'].reduce((n, s) => n + Object.values(data[s]).filter((m) => m.imagePath).length, 0);
  console.log(`✔ ${found} photos → ${path.relative(process.cwd(), file)}`);
  if (missing.length) console.warn(`  ⚠ sans photo libre : ${missing.join(', ')}`);

  const applied = await withTransaction(async (db) => {
    const { rows } = await db.query('SELECT se.id, sr.code FROM seasons se JOIN series sr ON sr.id = se.series_id WHERE se.year = $1', [year]);
    let total = 0;
    for (const season of rows) total += await applyCarMedia(db, season.code, season.id, year);
    return total;
  });
  console.log(`✔ ${applied} voitures mises à jour en base`);
}

main()
  .catch((err) => { console.error('✘ Échec :', err.message); process.exitCode = 1; })
  .finally(() => pool.end());
