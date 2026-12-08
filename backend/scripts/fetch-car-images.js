/**
 * fetch-car-images.js — cherche une photo libre (Wikimedia Commons) pour chaque voiture engagée.
 * (Le détail du fonctionnement est dans src/services/car-media.service.js.)
 *
 * Étapes :
 *  1. cherche et télécharge les miniatures dans public/cars/ ;
 *  2. écrit la liste dans db/data/cars-<année>.json ;
 *  3. enregistre les photos sur les voitures en base.
 * À lancer APRÈS les imports (il lit les voitures en base).
 *
 * Usage : npm run fetch:images [-- 2026] [--refresh]
 *         --refresh : rechercher à nouveau toutes les photos, même celles déjà trouvées
 */
const path = require('path');
const { pool, withTransaction } = require('../src/config/db');
const { buildCarMedia, writeCarMedia, applyCarMedia } = require('../src/services/car-media.service');

async function main() {
  // L'année est le premier argument de 4 chiffres ; sinon l'année en cours.
  const yearArg = process.argv.find((arg) => /^\d{4}$/.test(arg));
  const year = Number(yearArg) || new Date().getFullYear();
  const refresh = process.argv.includes('--refresh');

  console.log(`→ Photos des voitures ${year} (Wikimedia Commons)…`);
  const { data, missing } = await buildCarMedia(pool, year, { refresh });
  const file = writeCarMedia(data);

  let found = 0;
  for (const series of ['f1', 'wec']) {
    for (const media of Object.values(data[series])) {
      if (media.imagePath) found += 1;
    }
  }
  console.log(`✔ ${found} photos → ${path.relative(process.cwd(), file)}`);
  if (missing.length > 0) {
    console.warn(`  ⚠ sans photo libre : ${missing.join(', ')}`);
  }

  // Enregistrement en base, pour chaque championnat de l'année
  const applied = await withTransaction(async (db) => {
    const seasons = await db.query(
      'SELECT se.id, sr.code FROM seasons se JOIN series sr ON sr.id = se.series_id WHERE se.year = $1',
      [year],
    );
    let total = 0;
    for (const season of seasons.rows) {
      total += await applyCarMedia(db, season.code, season.id, year);
    }
    return total;
  });
  console.log(`✔ ${applied} voitures mises à jour en base`);
}

main()
  .catch((err) => {
    console.error('✘ Échec :', err.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
