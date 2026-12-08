/**
 * car-media.service.js — trouve une photo de chaque voiture sur Wikimedia Commons.
 *
 * Pourquoi Commons ? Les photos officielles F1 / WEC sont protégées par le droit d'auteur.
 * Commons n'héberge que des images libres (CC BY, CC BY-SA, domaine public) : on peut les
 * réutiliser à condition de citer l'auteur et la licence (affichés sous chaque photo dans l'app).
 *
 * Pour chaque voiture, on essaie plusieurs recherches, de la plus précise à la plus large :
 *  1. une photo de CETTE voiture : son numéro en WEC ("…TR010 Hybrid No.8…"), son pilote en F1 ;
 *  2. une photo du modèle pendant la saison, puis toutes années confondues ;
 *  3. en dernier recours, l'image principale de l'article Wikipedia du modèle.
 *
 * Les images sont téléchargées dans public/cars/ et servies par notre API (/media/…) :
 * l'app ne dépend pas de Wikimedia et peut garder les photos pour le mode hors connexion.
 */
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { sleep, getJson, getText, getBuffer } = require('../utils/http');
const { stripNoise, parseWikiTable, tableAfter, linkTarget, plain } = require('../utils/wikitext');

const COMMONS_API = 'https://commons.wikimedia.org/w/api.php';
const WIKI_API = 'https://en.wikipedia.org/w/api.php';
const THUMB_WIDTH = 640; // largeur des images téléchargées, en pixels
const REQUEST_DELAY_MS = 1000; // Commons limite le nombre de requêtes des robots
const PUBLIC_DIR = path.join(__dirname, '../../public');
const IMAGE_FILE = /\.(jpe?g|png)$/i; // on ignore les SVG (ce sont des logos ou des schémas)

function dataFile(year) {
  return path.join(__dirname, `../../db/data/cars-${year}.json`);
}

/** Appelle l'API MediaWiki (Commons ou Wikipedia) avec les paramètres donnés. */
function callApi(baseUrl, params) {
  const queryString = new URLSearchParams({ format: 'json', ...params });
  return getJson(`${baseUrl}?${queryString}`);
}

/** Premier élément d'un objet "pages" renvoyé par MediaWiki ({ "12345": {...} }), ou undefined. */
function firstPage(result) {
  const pages = (result && result.pages) || {};
  return Object.values(pages)[0];
}

// ---------------------------------------------------------------------------
// Recherches sur Commons / Wikipedia
// ---------------------------------------------------------------------------

/** Titres des fichiers image trouvés par une recherche Commons (10 au maximum). */
async function searchCommons(searchText) {
  await sleep(REQUEST_DELAY_MS);
  const response = await callApi(COMMONS_API, {
    action: 'query',
    list: 'search',
    srnamespace: '6', // 6 = espace des fichiers
    srlimit: '10',
    srsearch: `${searchText} filetype:bitmap`,
  });
  const hits = (response.query && response.query.search) || [];
  return hits.map((hit) => hit.title).filter((title) => IMAGE_FILE.test(title));
}

/** Image principale d'un article Wikipedia, si elle est sur Commons (donc libre). */
async function articleImage(article) {
  if (!article) return null;
  await sleep(REQUEST_DELAY_MS);
  const response = await callApi(WIKI_API, {
    action: 'query', titles: article, prop: 'pageimages', piprop: 'name', redirects: '1',
  });
  const page = firstPage(response.query);
  const name = page && page.pageimage;
  if (name && IMAGE_FILE.test(name)) {
    return `File:${name}`;
  }
  return null;
}

/**
 * Infos d'un fichier Commons : adresse de la miniature, page source, et crédit (auteur + licence).
 * Renvoie null si le fichier n'est pas sur Commons (ex. logo "fair use" hébergé localement : refusé).
 */
async function fileInfo(title) {
  await sleep(REQUEST_DELAY_MS);
  const response = await callApi(COMMONS_API, {
    action: 'query', titles: title, prop: 'imageinfo', iiprop: 'url|extmetadata', iiurlwidth: String(THUMB_WIDTH),
  });
  const page = firstPage(response.query);
  const info = page && page.imageinfo && page.imageinfo[0];
  if (!info) return null;

  // `a?.b` lit b seulement si a existe ; `x ?? y` vaut y seulement si x est absent (null/undefined).
  const meta = info.extmetadata ?? {};
  const artistHtml = meta.Artist?.value ?? 'Auteur inconnu';
  const artist = plain(artistHtml.replace(/<[^>]+>/g, '')); // retire les balises HTML
  const license = meta.LicenseShortName?.value ?? 'licence libre';

  return {
    thumbUrl: info.thumburl ?? info.url,
    source: info.descriptionurl,
    credit: `Photo : ${artist}, ${license}`.slice(0, 300),
  };
}

/** Met un texte entre guillemets pour une recherche exacte intitle:"…". */
function quoted(text) {
  return `"${text.replace(/"/g, '')}"`;
}

/** Retire les suffixes de version pour élargir la recherche : "Ferrari 296 GT3 Evo" → "Ferrari 296 GT3". */
function baseModel(model) {
  return model.replace(/\s+(Evo|EVO|\(\d{3}(\.\d)?\))$/g, '').trim();
}

/**
 * Cherche la meilleure photo d'une voiture et renvoie le titre du fichier Commons (ou null).
 * @param {{series:string, year:number, carNumber:string, carModel:string|null, carArticle:string|null,
 *          team:string|null, driverLastNames:string[]}} car
 */
async function findPhoto(car) {
  const model = car.carModel ? baseModel(car.carModel) : null;
  const hasCarNumber = (title) => new RegExp(`No\\.? ?${car.carNumber}\\b`).test(title);
  const acceptAll = () => true;

  // Liste des recherches à essayer, dans l'ordre. `accept` vérifie qu'un résultat convient.
  const attempts = [];

  if (model && car.series === 'wec') {
    attempts.push({ search: `intitle:${quoted(model)} intitle:${quoted(`No.${car.carNumber}`)} ${car.year}`, accept: hasCarNumber });
    attempts.push({ search: `intitle:${quoted(model)} intitle:${quoted(`No. ${car.carNumber}`)}`, accept: hasCarNumber });
    if (car.team) {
      attempts.push({ search: `intitle:${quoted(car.team)} intitle:${quoted(`No.${car.carNumber}`)}`, accept: hasCarNumber });
    }
  }

  if (model && car.series === 'f1') {
    for (const lastName of car.driverLastNames) {
      attempts.push({ search: `intitle:${quoted(model)} intitle:${quoted(lastName)}`, accept: acceptAll });
    }
  }

  if (model) {
    attempts.push({ search: `intitle:${quoted(model)} ${car.year}`, accept: acceptAll });
    // Toutes années confondues. En WEC on exige un contexte "course" pour éviter la version route du modèle.
    const racingWords = car.series === 'wec' ? ' WEC OR "Le Mans" OR Hours OR GT3' : '';
    attempts.push({ search: `intitle:${quoted(model)}${racingWords}`, accept: acceptAll });
  }

  for (const attempt of attempts) {
    const titles = await searchCommons(attempt.search);
    const match = titles.find(attempt.accept);
    if (match) return match;
  }
  return articleImage(car.carArticle);
}

/**
 * F1 : pour chaque numéro de voiture, l'article Wikipedia du châssis (ex. "10" → "Alpine A526").
 * Lu dans le tableau des engagés de l'article de la saison.
 */
async function f1Chassis(year) {
  const url = `https://en.wikipedia.org/w/index.php?title=${year}_Formula_One_World_Championship&action=raw`;
  const wiki = stripNoise(await getText(url));
  const grid = parseWikiTable(tableAfter(wiki, '== Entries =='));
  const header = grid.find((row) => row.some((title) => /Chassis/.test(title)));
  const chassisCol = header.findIndex((title) => /Chassis/.test(title));

  const chassisByNumber = new Map();
  for (const row of grid) {
    const chassis = linkTarget(row[chassisCol] ?? '');
    if (!chassis || /Chassis/.test(row[chassisCol])) continue; // pas de châssis, ou ligne d'en-tête

    // La colonne des numéros liste les voitures de l'écurie : "10<br>43", parfois "31<br>50<br>TBC<br>87".
    // On cherche dans chaque cellule une liste composée uniquement de numéros (et de "TBC").
    for (const cell of row) {
      const parts = cell.split(/<br\s*\/?>/i).map((part) => plain(part));
      const numbers = parts.filter((part) => /^\d{1,2}$/.test(part));
      const onlyNumbers = parts.every((part) => /^(\d{1,2}|TBC)$/i.test(part));
      if (numbers.length > 0 && onlyNumbers) {
        for (const number of numbers) {
          chassisByNumber.set(number, chassis);
        }
      }
    }
  }
  return chassisByNumber;
}

/** Lit un fichier JSON, ou renvoie `fallback` s'il n'existe pas. */
function readJsonIfExists(file, fallback) {
  if (!fs.existsSync(file)) return fallback;
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

// ---------------------------------------------------------------------------
// Fonctions principales
// ---------------------------------------------------------------------------

/**
 * Cherche et télécharge les photos de toutes les voitures de la saison (d'après les engagements en base).
 * Une photo déjà trouvée (et toujours présente sur le disque) n'est pas recherchée à nouveau, sauf si refresh = true.
 *
 * @returns {Promise<{data: object, missing: string[]}>} data = contenu du fichier cars-<année>.json,
 *          missing = voitures sans photo libre
 */
async function buildCarMedia(db, year, options = {}) {
  const refresh = options.refresh || false;

  // Toutes les voitures de la saison, avec le nom de famille de leurs pilotes
  const carsQuery = await db.query(
    `SELECT sr.code AS series, e.car_number, e.car_model, max(t.name) AS team,
            array_agg(d.last_name ORDER BY ed.rounds IS NOT NULL, d.last_name) AS drivers
       FROM entries e
       JOIN seasons se ON se.id = e.season_id AND se.year = $1
       JOIN series sr ON sr.id = se.series_id
       JOIN teams t ON t.id = e.team_id
       LEFT JOIN entry_drivers ed ON ed.entry_id = e.id
       LEFT JOIN drivers d ON d.id = ed.driver_id
      GROUP BY sr.code, e.id
      ORDER BY sr.code, e.car_number`,
    [year],
  );
  const cars = carsQuery.rows;

  // F1 : modèle de châssis par numéro. WEC : article Wikipedia du modèle par numéro (s'il y a un fichier WEC).
  const chassis = await f1Chassis(year);
  const wecArticles = new Map();
  try {
    const wec = JSON.parse(fs.readFileSync(path.join(__dirname, `../../db/data/wec-${year}.json`), 'utf8'));
    for (const entry of wec.entries) {
      wecArticles.set(entry.carNumber, entry.carArticle);
    }
  } catch {
    // pas de données WEC : on se contentera des recherches par modèle
  }

  fs.mkdirSync(path.join(PUBLIC_DIR, 'cars'), { recursive: true });
  const previous = refresh ? {} : readJsonIfExists(dataFile(year), {});

  const data = { season: year, generatedAt: new Date().toISOString(), source: 'Wikimedia Commons', f1: {}, wec: {} };
  const missing = [];

  for (const car of cars) {
    const isF1 = car.series === 'f1';
    const carModel = isF1 ? (chassis.get(car.car_number) ?? null) : car.car_model;

    // Déjà trouvée lors d'une exécution précédente ?
    const known = previous[car.series] && previous[car.series][car.car_number];
    if (known && known.imagePath && fs.existsSync(path.join(PUBLIC_DIR, known.imagePath))) {
      data[car.series][car.car_number] = { ...known, carModel };
      continue;
    }

    const title = await findPhoto({
      series: car.series,
      year,
      carNumber: car.car_number,
      carModel,
      carArticle: isF1 ? carModel : wecArticles.get(car.car_number),
      team: car.team,
      driverLastNames: car.drivers.filter(Boolean),
    });
    const info = title ? await fileInfo(title) : null;

    if (!info) {
      missing.push(`${car.series} #${car.car_number} ${carModel ?? ''}`);
      data[car.series][car.car_number] = { carModel };
      continue;
    }

    // Le nom du fichier contient une empreinte du titre : si la photo change, le nom change aussi,
    // donc aucun cache (téléphone, navigateur) ne garde l'ancienne image.
    const hash = crypto.createHash('sha1').update(title).digest('hex').slice(0, 8);
    const imagePath = `cars/${car.series}-${car.car_number}-${hash}.jpg`;
    const target = path.join(PUBLIC_DIR, imagePath);
    if (!fs.existsSync(target)) {
      await sleep(REQUEST_DELAY_MS);
      fs.writeFileSync(target, await getBuffer(info.thumbUrl));
    }
    data[car.series][car.car_number] = { carModel, imagePath, credit: info.credit, source: info.source };
  }

  return { data, missing };
}

/** Écrit db/data/cars-<année>.json et renvoie son chemin. */
function writeCarMedia(data) {
  const file = dataFile(data.season);
  fs.writeFileSync(file, `${JSON.stringify(data, null, 2)}\n`);
  return file;
}

/**
 * Recopie les photos (et le modèle de châssis F1) du fichier cars-<année>.json vers les engagements en base.
 * Appelé à la fin de chaque import. Sans fichier, ne fait rien.
 * Seules les voitures dont les infos changent sont réécrites (pour ne pas déclencher de synchro inutile).
 *
 * @returns {Promise<number>} nombre de voitures mises à jour
 */
async function applyCarMedia(db, series, seasonId, year) {
  if (!fs.existsSync(dataFile(year))) return 0;

  const file = JSON.parse(fs.readFileSync(dataFile(year), 'utf8'));
  const media = file[series] || {};

  let applied = 0;
  for (const [carNumber, m] of Object.entries(media)) {
    const result = await db.query(
      `UPDATE entries SET car_model = COALESCE($3, car_model), image_path = $4, image_credit = $5, image_source = $6
        WHERE season_id = $1 AND car_number = $2
          AND (COALESCE($3, car_model), $4, $5, $6) IS DISTINCT FROM (car_model, image_path, image_credit, image_source)`,
      [seasonId, carNumber, m.carModel ?? null, m.imagePath ?? null, m.credit ?? null, m.source ?? null],
    );
    applied += result.rowCount;
  }
  return applied;
}

module.exports = { buildCarMedia, writeCarMedia, applyCarMedia };
