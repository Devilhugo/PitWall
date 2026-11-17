/**
 * Photos des voitures, depuis Wikimedia Commons (images sous licence libre, créditées).
 *
 * Les photos officielles F1 / WEC sont protégées par le droit d'auteur. Commons n'héberge que des
 * fichiers libres (CC BY, CC BY-SA, domaine public) : on peut les réutiliser en citant l'auteur et la licence.
 *
 * Pour chaque voiture, on cherche du plus précis au plus général :
 *  1. une photo de CETTE voiture : son numéro en WEC ("…TR010 Hybrid No.8…", ou équipe + numéro),
 *     son pilote en F1 ("Alpine A526 of Pierre Gasly") ;
 *  2. une photo du modèle pendant la saison, puis toutes années confondues (version course en WEC) ;
 *  3. en dernier recours, l'image principale de l'article Wikipedia du modèle (parfois la version route).
 * Les miniatures sont téléchargées dans public/cars/ et servies par l'API (/media/…) : l'app ne dépend
 * pas de Wikimedia, et peut les garder en cache pour le mode hors ligne.
 */
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { sleep, getJson, getText, getBuffer } = require('../utils/http');
const { stripNoise, parseWikiTable, tableAfter, linkTarget, plain } = require('../utils/wikitext');

const COMMONS_API = 'https://commons.wikimedia.org/w/api.php';
const WIKI_API = 'https://en.wikipedia.org/w/api.php';
const THUMB_WIDTH = 640;
const REQUEST_DELAY_MS = 1000; // Commons limite le débit des robots
const PUBLIC_DIR = path.join(__dirname, '../../public');
const dataFile = (year) => path.join(__dirname, `../../db/data/cars-${year}.json`);

const api = (base, params) => getJson(`${base}?${new URLSearchParams({ format: 'json', ...params })}`);

/** Premiers fichiers image (pas de SVG : ce sont des logos ou des plans) répondant à une recherche Commons. */
async function searchCommons(query) {
  await sleep(REQUEST_DELAY_MS);
  const { query: result } = await api(COMMONS_API, {
    action: 'query', list: 'search', srnamespace: '6', srlimit: '10', srsearch: `${query} filetype:bitmap`,
  });
  return (result?.search ?? []).map((r) => r.title).filter((t) => /\.(jpe?g|png)$/i.test(t));
}

/** Image principale d'un article Wikipedia, si elle est hébergée sur Commons (donc libre). */
async function articleImage(article) {
  if (!article) return null;
  await sleep(REQUEST_DELAY_MS);
  const { query: result } = await api(WIKI_API, { action: 'query', titles: article, prop: 'pageimages', piprop: 'name', redirects: '1' });
  const name = Object.values(result?.pages ?? {})[0]?.pageimage;
  return name && /\.(jpe?g|png)$/i.test(name) ? `File:${name}` : null;
}

/** URL de la miniature, auteur et licence d'un fichier Commons (null s'il n'est pas sur Commons). */
async function fileInfo(title) {
  await sleep(REQUEST_DELAY_MS);
  const { query: result } = await api(COMMONS_API, {
    action: 'query', titles: title, prop: 'imageinfo', iiprop: 'url|extmetadata', iiurlwidth: String(THUMB_WIDTH),
  });
  const info = Object.values(result?.pages ?? {})[0]?.imageinfo?.[0];
  if (!info) return null; // fichier local non libre (ex. logo en "fair use") : refusé
  const meta = info.extmetadata ?? {};
  const artist = plain((meta.Artist?.value ?? 'Auteur inconnu').replace(/<[^>]+>/g, ''));
  const license = meta.LicenseShortName?.value ?? 'licence libre';
  return { thumbUrl: info.thumburl ?? info.url, source: info.descriptionurl, credit: `Photo : ${artist}, ${license}`.slice(0, 300) };
}

/** Échappe les guillemets pour les recherches intitle:"…". */
const quoted = (s) => `"${s.replace(/"/g, '')}"`;

/** Modèle sans les suffixes de version, pour élargir la recherche ("Ferrari 296 GT3 Evo" -> "Ferrari 296 GT3"). */
const baseModel = (model) => model.replace(/\s+(Evo|EVO|\(\d{3}(\.\d)?\))$/g, '').trim();

/**
 * Cherche la meilleure photo d'une voiture.
 * @param {{series:string, year:number, carNumber:string, carModel:string|null, carArticle:string|null, team:string|null, driverLastNames:string[]}} car
 */
async function findPhoto(car) {
  const model = car.carModel ? baseModel(car.carModel) : null;
  const numberPattern = new RegExp(`No\\.? ?${car.carNumber}\\b`);
  const attempts = [];
  if (model && car.series === 'wec') {
    attempts.push({ query: `intitle:${quoted(model)} intitle:${quoted(`No.${car.carNumber}`)} ${car.year}`, accept: (t) => numberPattern.test(t) });
    attempts.push({ query: `intitle:${quoted(model)} intitle:${quoted(`No. ${car.carNumber}`)}`, accept: (t) => numberPattern.test(t) });
    if (car.team) attempts.push({ query: `intitle:${quoted(car.team)} intitle:${quoted(`No.${car.carNumber}`)}`, accept: (t) => numberPattern.test(t) });
  }
  if (model && car.series === 'f1') {
    for (const name of car.driverLastNames) attempts.push({ query: `intitle:${quoted(model)} intitle:${quoted(name)}`, accept: () => true });
  }
  if (model) {
    attempts.push({ query: `intitle:${quoted(model)} ${car.year}`, accept: () => true });
    // Toutes années : en WEC on exige un contexte course, pour éviter la version route du modèle.
    const racing = car.series === 'wec' ? ' WEC OR "Le Mans" OR Hours OR GT3' : '';
    attempts.push({ query: `intitle:${quoted(model)}${racing}`, accept: () => true });
  }

  for (const { query, accept } of attempts) {
    const title = (await searchCommons(query)).find(accept);
    if (title) return title;
  }
  return articleImage(car.carArticle);
}

/** F1 : numéro de voiture -> article du châssis, d'après le tableau des engagés de la saison. */
async function f1Chassis(year) {
  const wiki = stripNoise(await getText(`https://en.wikipedia.org/w/index.php?title=${year}_Formula_One_World_Championship&action=raw`));
  const grid = parseWikiTable(tableAfter(wiki, '== Entries =='));
  const header = grid.find((row) => row.some((h) => /Chassis/.test(h)));
  const chassisCol = header.findIndex((h) => /Chassis/.test(h));
  const byNumber = new Map();
  for (const row of grid) {
    const chassis = linkTarget(row[chassisCol] ?? '');
    if (!chassis || /Chassis/.test(row[chassisCol])) continue;
    // La colonne des numéros liste les voitures de l'écurie ("10<br>43", parfois "31<br>50<br>TBC<br>87").
    for (const cell of row) {
      const tokens = cell.split(/<br\s*\/?>/i).map((n) => plain(n));
      const numbers = tokens.filter((n) => /^\d{1,2}$/.test(n));
      if (numbers.length && tokens.every((n) => /^(\d{1,2}|TBC)$/i.test(n))) numbers.forEach((n) => byNumber.set(n, chassis));
    }
  }
  return byNumber;
}

/**
 * Cherche et télécharge les photos de toutes les voitures de la saison (lit les engagements en base).
 * @returns {Promise<{data: object, missing: string[]}>}
 */
async function buildCarMedia(db, year, { refresh = false } = {}) {
  const { rows: cars } = await db.query(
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
  const chassis = await f1Chassis(year);
  const wecArticles = new Map();
  try {
    const wec = JSON.parse(fs.readFileSync(path.join(__dirname, `../../db/data/wec-${year}.json`), 'utf8'));
    wec.entries.forEach((e) => wecArticles.set(e.carNumber, e.carArticle));
  } catch { /* pas de données WEC : on se contentera des recherches par modèle */ }

  fs.mkdirSync(path.join(PUBLIC_DIR, 'cars'), { recursive: true });
  // Reprise : une photo déjà trouvée (et présente sur disque) n'est pas recherchée à nouveau, sauf refresh.
  const previous = !refresh && fs.existsSync(dataFile(year)) ? JSON.parse(fs.readFileSync(dataFile(year), 'utf8')) : {};
  const data = { season: year, generatedAt: new Date().toISOString(), source: 'Wikimedia Commons', f1: {}, wec: {} };
  const missing = [];
  for (const car of cars) {
    const isF1 = car.series === 'f1';
    const carModel = isF1 ? chassis.get(car.car_number) ?? null : car.car_model;
    const known = previous[car.series]?.[car.car_number];
    if (known?.imagePath && fs.existsSync(path.join(PUBLIC_DIR, known.imagePath))) {
      data[car.series][car.car_number] = { ...known, carModel };
      continue;
    }
    const title = await findPhoto({
      series: car.series, year, carNumber: car.car_number, carModel,
      carArticle: isF1 ? carModel : wecArticles.get(car.car_number), team: car.team, driverLastNames: car.drivers.filter(Boolean),
    });
    const info = title ? await fileInfo(title) : null;
    if (!info) {
      missing.push(`${car.series} #${car.car_number} ${carModel ?? ''}`);
      data[car.series][car.car_number] = { carModel };
      continue;
    }
    // Le nom de fichier change avec la photo : un cache (mobile, navigateur) ne garde jamais une ancienne image.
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

function writeCarMedia(data) {
  fs.writeFileSync(dataFile(data.season), `${JSON.stringify(data, null, 2)}\n`);
  return dataFile(data.season);
}

/**
 * Applique les photos (et le châssis F1) aux engagements d'une saison. Appelé à la fin de chaque import.
 * Sans fichier de photos, ne fait rien. Seules les lignes qui changent sont réécrites.
 */
async function applyCarMedia(db, series, seasonId, year) {
  if (!fs.existsSync(dataFile(year))) return 0;
  const media = JSON.parse(fs.readFileSync(dataFile(year), 'utf8'))[series] ?? {};
  let applied = 0;
  for (const [carNumber, m] of Object.entries(media)) {
    const { rowCount } = await db.query(
      `UPDATE entries SET car_model = COALESCE($3, car_model), image_path = $4, image_credit = $5, image_source = $6
        WHERE season_id = $1 AND car_number = $2
          AND (COALESCE($3, car_model), $4, $5, $6) IS DISTINCT FROM (car_model, image_path, image_credit, image_source)`,
      [seasonId, carNumber, m.carModel ?? null, m.imagePath ?? null, m.credit ?? null, m.source ?? null],
    );
    applied += rowCount;
  }
  return applied;
}

module.exports = { buildCarMedia, writeCarMedia, applyCarMedia };
