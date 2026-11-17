/**
 * Construit les données WEC d'une saison à partir des sources officielles publiques.
 *
 * Le WEC n'a pas d'API publique. On combine donc :
 *  - fiawec.com (site officiel) : horaires de chaque session, lus dans les données
 *    structurées JSON-LD (schema.org/SportsEvent) des pages de course ;
 *  - Wikipedia (qui cite les listes d'engagés et classements officiels FIA WEC) :
 *    calendrier, engagés, équipages, et position en catégorie de chaque voiture à chaque manche.
 *
 * Résultat : db/data/wec-<année>.json, versionné avec le projet (l'import en base ne dépend pas du réseau).
 * Utilisé par `npm run fetch:wec` et par l'actualisation automatique après chaque course.
 */
const fs = require('fs');
const path = require('path');
const { frenchCountry } = require('../utils/countries');
const { sleep, getText } = require('../utils/http');
const { stripNoise, parseWikiTable, tableAfter, flagOf, linkTarget, plain, slug } = require('../utils/wikitext');

const FIAWEC = 'https://www.fiawec.com/en/race';
const wikiTitle = (year) => `${year}_FIA_World_Endurance_Championship`;
const dataFile = (year) => path.join(__dirname, `../../db/data/wec-${year}.json`);

// Barème officiel FIA WEC (classement par catégorie) + 1 point pour la pole.
const POINTS = {
  6: [25, 18, 15, 12, 10, 8, 6, 4, 2, 1],
  8: [38, 27, 23, 18, 15, 12, 9, 6, 3, 2],
  24: [50, 36, 30, 24, 20, 16, 12, 8, 4, 2],
};
const POLE_POINTS = 1;

// Couleurs génériques par constructeur (les logos sont protégés : on n'utilise que des couleurs).
const BRAND_COLORS = [
  ['Toyota', '#EB0A1E'], ['Ferrari', '#DC0000'], ['BMW', '#1C69D4'], ['Cadillac', '#B5975B'],
  ['Alpine', '#0093CC'], ['Peugeot', '#7FBA00'], ['Aston Martin', '#00665E'], ['Genesis', '#9E1B32'],
  ['Porsche', '#C4A000'], ['McLaren', '#FF8000'], ['Mercedes', '#00A19C'], ['Ford', '#003478'],
  ['Corvette', '#FFC20E'], ['Lexus', '#5A5A5A'], ['Lamborghini', '#DDB321'],
];

/** "All" -> null (toute la saison) ; "1–2, 4, 6–8" -> [1, 2, 4, 6, 7, 8]. */
function parseRounds(value) {
  const text = plain(value);
  if (/^all$/i.test(text)) return null;
  const rounds = [];
  for (const part of text.split(',')) {
    const [from, to] = part.split(/[–-]/).map((n) => Number(n.trim()));
    if (!Number.isInteger(from)) continue;
    for (let r = from; r <= (Number.isInteger(to) ? to : from); r += 1) rounds.push(r);
  }
  return rounds.length ? rounds : null;
}

function splitName(fullName) {
  const [first, ...rest] = fullName.split(' ');
  return { firstName: first, lastName: rest.join(' ') || first };
}

function parseEntries(wiki, category) {
  const grid = parseWikiTable(tableAfter(wiki, `=== ${category === 'HYPERCAR' ? 'Hypercar' : 'LMGT3'} ===`));
  const [header, ...rows] = grid;
  // Recherche sur le texte brut : "No." est dans un modèle {{Tooltip}} que plain() effacerait.
  const col = (pattern) => header.findIndex((h) => pattern.test(h));
  const idx = {
    entrant: col(/^\s*Entrant/), car: col(/^\s*Car\s*$/), number: col(/No\./), driver: col(/^\s*Drivers?/), rounds: col(/^\s*Rounds/),
  };

  const entries = new Map();
  for (const row of rows) {
    const number = plain(row[idx.number] ?? '');
    if (!/^\d+$/.test(number)) continue;
    const entrant = row[idx.entrant];
    const driverCell = row[idx.driver];
    if (!entries.has(number)) {
      const carModel = plain(row[idx.car]);
      entries.set(number, {
        carNumber: number,
        category,
        carModel,
        carArticle: linkTarget(row[idx.car]), // article Wikipedia du modèle (pour sa photo)
        team: plain(entrant),
        teamNationality: frenchCountry(flagOf(entrant)),
        color: BRAND_COLORS.find(([brand]) => carModel.includes(brand))?.[1] ?? '#888888',
        crew: [],
      });
    }
    const name = plain(driverCell);
    if (name) {
      entries.get(number).crew.push({ name, nationality: frenchCountry(flagOf(driverCell)), rounds: parseRounds(row[idx.rounds] ?? 'All') });
    }
  }
  return [...entries.values()];
}

function parseCalendar(wiki) {
  const grid = parseWikiTable(tableAfter(wiki, '== Calendar =='));
  const races = [];
  for (const row of grid) {
    if (/Cancelled/i.test(row.join(' '))) break; // la suite du tableau liste les courses annulées
    const round = Number(plain(row[0] ?? ''));
    if (Number.isInteger(round) && round > 0) {
      races.push({ round, name: plain(row[1]), circuit: plain(row[2]), country: frenchCountry(flagOf(row[3])) });
    }
  }
  return races;
}

/** Cellule de classement -> { classPosition, status, pole } ou null si la voiture n'a pas couru. */
function parseResultCell(cell) {
  const pole = /'''/.test(cell); // gras = pole position
  const value = plain(cell);
  if (!value || /^(WD|DNA|EX)$/i.test(value)) return null;
  if (/^\d+$/.test(value)) return { classPosition: Number(value), status: 'FINISHED', pole };
  const status = { RET: 'RET', NC: 'NC', DSQ: 'DSQ', DNS: 'DNS' }[value.toUpperCase()] ?? value.toUpperCase();
  return { classPosition: null, status, pole };
}

/**
 * Tableau de classement : clé (nom du pilote, ou numéro de voiture) -> { cells: [manche 1…n], points }.
 * @param {(key: string) => boolean} keyFilter garde les lignes dont la clé (colonne 2) est valide
 */
function parseStandings(wiki, heading, roundCount, keyFilter) {
  const standings = new Map();
  for (const row of parseWikiTable(tableAfter(wiki, heading)).slice(1)) {
    const key = plain(row[1] ?? '');
    if (row.length < 3 + roundCount || !keyFilter(key)) continue;
    standings.set(key, { cells: row.slice(3, 3 + roundCount), points: Number(plain(row[3 + roundCount])) || 0 });
  }
  return standings;
}

/** Parcourt récursivement les blocs JSON-LD et renvoie tous les SportsEvent. */
function sportsEvents(html) {
  const events = [];
  const visit = (node) => {
    if (Array.isArray(node)) {
      node.forEach(visit);
    } else if (node && typeof node === 'object') {
      if (node['@type'] === 'SportsEvent' && node.startDate) events.push(node);
      Object.values(node).forEach(visit);
    }
  };
  for (const [, json] of html.matchAll(/<script[^>]*application\/ld\+json[^>]*>([\s\S]*?)<\/script>/g)) {
    try { visit(JSON.parse(json)); } catch { /* bloc JSON-LD invalide : ignoré */ }
  }
  return events;
}

/** Nom de session officiel -> session PitWall (seules les sessions Hypercar sont gardées, pour la deadline). */
function mapSession(name) {
  const practice = name.match(/^Free Practice (\d)/);
  if (practice) return { ref: `FP${practice[1]}`, type: 'PRACTICE' };
  if (/^Qualifying - HYPERCAR/i.test(name)) return { ref: 'Q', type: 'QUALIFYING' };
  if (/^Hyperpole( \d)? - HYPERCAR/i.test(name)) return { ref: 'HP', type: 'HYPERPOLE' };
  if (/^Race\b/.test(name)) return { ref: 'R', type: 'RACE' };
  return null;
}

async function fetchTimetables(year) {
  // Les liens vers toutes les manches figurent sur chaque page de course.
  const seed = await getText(`${FIAWEC}/6-hours-of-imola-${year}`);
  const slugs = [...new Set([...seed.matchAll(new RegExp(`/en/race/([a-z0-9-]+-${year})`, 'g'))].map((m) => m[1]))]
    .filter((s) => !/prologue|heures/.test(s));

  const races = [];
  for (const raceSlug of slugs) {
    await sleep(500);
    const events = sportsEvents(await getText(`${FIAWEC}/${raceSlug}`)).filter((e) => !/Cancelled/i.test(e.eventStatus ?? ''));
    const sessions = new Map();
    for (const event of events) {
      const session = mapSession(event.name);
      // Plusieurs Hyperpoles (Le Mans) : on garde la dernière, celle qui attribue la pole.
      if (session && (!sessions.has(session.ref) || event.startDate > sessions.get(session.ref).startAt)) {
        sessions.set(session.ref, { ...session, startAt: new Date(event.startDate).toISOString() });
      }
    }
    if (sessions.has('R')) races.push({ slug: raceSlug, sessions: [...sessions.values()].sort((a, b) => a.startAt.localeCompare(b.startAt)) });
  }
  return races.sort((a, b) => a.sessions.at(-1).startAt.localeCompare(b.sessions.at(-1).startAt));
}

/**
 * Télécharge et assemble les données d'une saison.
 * @returns {Promise<{data: object, mismatches: string[]}>} mismatches = écarts de points avec les totaux publiés
 */
async function buildWecData(year) {
  const wiki = stripNoise(await getText(`https://en.wikipedia.org/w/index.php?title=${wikiTitle(year)}&action=raw`));
  const calendar = parseCalendar(wiki);
  const entries = [...parseEntries(wiki, 'HYPERCAR'), ...parseEntries(wiki, 'LMGT3')];
  const timetables = await fetchTimetables(year);
  if (timetables.length !== calendar.length) {
    throw new Error(`${timetables.length} pages de course sur fiawec.com pour ${calendar.length} manches au calendrier`);
  }

  const anyName = (key) => key && !/^(Pos|Driver)/.test(key);
  const standings = new Map([
    ...parseStandings(wiki, "====Hypercar World Endurance Drivers' Championship====", calendar.length, anyName),
    ...parseStandings(wiki, '====FIA Endurance Trophy for LMGT3 Drivers====', calendar.length, anyName),
  ]);
  // Classement par voiture (LMGT3) : plus fiable que celui des pilotes quand ils divergent.
  const carStandings = parseStandings(wiki, '====FIA Endurance Trophy for LMGT3 Teams====', calendar.length, (key) => /^\d+$/.test(key));

  const races = calendar.map((race, i) => {
    const raceStart = timetables[i].sessions.find((s) => s.ref === 'R').startAt;
    const scale = /24 Hours/.test(race.name) ? POINTS[24] : (/8 Hours|10 Hours|1812/.test(race.name) ? POINTS[8] : POINTS[6]);
    const { sessions } = timetables[i];
    // Le point de pole est attribué en Hyperpole. Si elle est annulée (Fuji 2026), la grille vient
    // des qualifications : la pole compte pour les pronostics mais ne rapporte pas de point.
    const poleRef = sessions.some((s) => s.ref === 'HP') ? 'HP' : 'Q';
    const polePoints = poleRef === 'HP' ? POLE_POINTS : 0;
    const results = { R: [], [poleRef]: [] };

    for (const entry of entries) {
      // LMGT3 : classement par voiture. Hypercar (pas de classement par voiture publié) : la ligne
      // d'un pilote de l'équipage présent à cette manche donne le résultat de la voiture.
      const crew = entry.crew.filter((d) => !d.rounds || d.rounds.includes(race.round));
      const rawCells = carStandings.has(entry.carNumber)
        ? [carStandings.get(entry.carNumber).cells[i]]
        : crew.map((d) => standings.get(d.name)?.cells[i]);
      const cells = rawCells.filter(Boolean).map(parseResultCell).filter(Boolean);
      if (cells.length > 0) {
        const { classPosition, status } = cells[0];
        const pole = cells.some((c) => c.pole);
        const points = (classPosition ? scale[classPosition - 1] ?? 0 : 0) + (pole ? polePoints : 0);
        results.R.push({ carNumber: entry.carNumber, classPosition, status, points });
        if (pole) results[poleRef].push({ carNumber: entry.carNumber, classPosition: 1 });
      }
    }
    return { ...race, startAt: raceStart, sessions, results, source: `${FIAWEC}/${timetables[i].slug}` };
  });

  // Contrôle : les points recalculés doivent égaler le total publié de chaque voiture (LMGT3) et de chaque pilote.
  // Un écart restant vient en général d'une pénalité propre à un pilote, ou d'une incohérence de la source.
  const mismatches = [];
  const carPoints = (carNumber, rounds) => races.filter((r) => !rounds || rounds.includes(r.round))
    .flatMap((r) => r.results.R.filter((x) => x.carNumber === carNumber)).reduce((sum, x) => sum + x.points, 0);
  for (const [carNumber, { points }] of carStandings) {
    if (carPoints(carNumber, null) !== points) mismatches.push(`voiture #${carNumber} : ${carPoints(carNumber, null)} calculés / ${points} publiés`);
  }
  for (const entry of entries) {
    for (const driver of entry.crew) {
      const official = standings.get(driver.name)?.points;
      const computed = carPoints(entry.carNumber, driver.rounds);
      if (official !== undefined && computed !== official) {
        mismatches.push(`${driver.name} (#${entry.carNumber}) : ${computed} calculés / ${official} publiés`);
      }
    }
  }

  const data = {
    season: year,
    generatedAt: new Date().toISOString(),
    sources: [`https://en.wikipedia.org/wiki/${wikiTitle(year)}`, `${FIAWEC}/…  (horaires JSON-LD)`],
    teams: [...new Map(entries.map((e) => [slug(e.team), { ref: slug(e.team), name: e.team, nationality: e.teamNationality, color: e.color }])).values()],
    drivers: [...new Map(entries.flatMap((e) => e.crew).map((d) => [slug(d.name), { ref: `wec:${slug(d.name)}`, ...splitName(d.name), nationality: d.nationality }])).values()],
    entries: entries.map((e) => ({
      carNumber: e.carNumber,
      category: e.category,
      carModel: e.carModel,
      carArticle: e.carArticle,
      team: slug(e.team),
      crew: e.crew.map((d) => ({ driver: `wec:${slug(d.name)}`, rounds: d.rounds })),
    })),
    races,
  };
  return { data, mismatches };
}

function writeWecData(data) {
  const file = dataFile(data.season);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, `${JSON.stringify(data, null, 2)}\n`);
  return file;
}

function readWecData(year) {
  const file = dataFile(year);
  if (!fs.existsSync(file)) throw new Error(`Fichier absent : ${file} (lancer npm run fetch:wec -- ${year})`);
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

module.exports = { buildWecData, writeWecData, readWecData };
