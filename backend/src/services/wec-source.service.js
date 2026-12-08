/**
 * wec-source.service.js — fabrique les données WEC d'une saison à partir de sources publiques.
 *
 * Le WEC n'a pas d'API publique. On combine donc deux sources :
 *  - fiawec.com (site officiel) : l'horaire de chaque session. Il est lu dans les données "JSON-LD"
 *    (schema.org/SportsEvent) que le site place dans ses pages pour les moteurs de recherche ;
 *  - Wikipedia (qui reprend les documents officiels FIA WEC) : calendrier, voitures engagées,
 *    équipages, et classement de chaque voiture à chaque manche.
 *
 * Le résultat est écrit dans db/data/wec-<année>.json, qui est versionné avec le projet :
 * l'import en base (wec-import.service.js) n'a donc pas besoin d'Internet.
 * Utilisé par `npm run fetch:wec` et par la mise à jour automatique après chaque course.
 */
const fs = require('fs');
const path = require('path');
const { frenchCountry } = require('../utils/countries');
const { sleep, getText } = require('../utils/http');
const { stripNoise, parseWikiTable, tableAfter, flagOf, linkTarget, plain, slug } = require('../utils/wikitext');

const FIAWEC = 'https://www.fiawec.com/en/race';

function wikiTitle(year) {
  return `${year}_FIA_World_Endurance_Championship`;
}

function dataFile(year) {
  return path.join(__dirname, `../../db/data/wec-${year}.json`);
}

// Barème officiel FIA WEC (dans chaque catégorie), selon la durée de la course.
// Index 0 = points du 1er, index 1 = points du 2e, etc.
const POINTS = {
  6: [25, 18, 15, 12, 10, 8, 6, 4, 2, 1], // courses de 6 heures
  8: [38, 27, 23, 18, 15, 12, 9, 6, 3, 2], // courses de 8 ou 10 heures
  24: [50, 36, 30, 24, 20, 16, 12, 8, 4, 2], // 24 Heures du Mans
};
const POLE_POINTS = 1; // 1 point pour la pole position

// Couleur associée à chaque constructeur (les logos sont protégés : on se contente d'une couleur).
const BRAND_COLORS = [
  ['Toyota', '#EB0A1E'], ['Ferrari', '#DC0000'], ['BMW', '#1C69D4'], ['Cadillac', '#B5975B'],
  ['Alpine', '#0093CC'], ['Peugeot', '#7FBA00'], ['Aston Martin', '#00665E'], ['Genesis', '#9E1B32'],
  ['Porsche', '#C4A000'], ['McLaren', '#FF8000'], ['Mercedes', '#00A19C'], ['Ford', '#003478'],
  ['Corvette', '#FFC20E'], ['Lexus', '#5A5A5A'], ['Lamborghini', '#DDB321'],
];

/** Couleur du constructeur trouvé dans le nom du modèle ("Toyota TR010 Hybrid" → rouge Toyota), sinon gris. */
function brandColor(carModel) {
  for (const [brand, color] of BRAND_COLORS) {
    if (carModel.includes(brand)) return color;
  }
  return '#888888';
}

// ---------------------------------------------------------------------------
// Lecture de Wikipedia
// ---------------------------------------------------------------------------

/**
 * Manches disputées par un pilote.
 * "All" → null (toute la saison) ; "1–2, 4, 6–8" → [1, 2, 4, 6, 7, 8]
 */
function parseRounds(value) {
  const text = plain(value);
  if (/^all$/i.test(text)) return null;

  const rounds = [];
  for (const part of text.split(',')) {
    // "6–8" → de 6 à 8 ; "4" → de 4 à 4
    const bounds = part.split(/[–-]/).map((n) => Number(n.trim()));
    const from = bounds[0];
    const to = Number.isInteger(bounds[1]) ? bounds[1] : from;
    if (!Number.isInteger(from)) continue;
    for (let round = from; round <= to; round += 1) {
      rounds.push(round);
    }
  }
  return rounds.length > 0 ? rounds : null;
}

/** "Sébastien Buemi" → { firstName: 'Sébastien', lastName: 'Buemi' } */
function splitName(fullName) {
  const [first, ...rest] = fullName.split(' ');
  return { firstName: first, lastName: rest.join(' ') || first };
}

/**
 * Lit le tableau des engagés d'une catégorie ('HYPERCAR' ou 'LMGT3').
 * Une voiture occupe plusieurs lignes (une par pilote) : on les regroupe par numéro.
 */
function parseEntries(wiki, category) {
  const sectionTitle = category === 'HYPERCAR' ? '=== Hypercar ===' : '=== LMGT3 ===';
  const [header, ...rows] = parseWikiTable(tableAfter(wiki, sectionTitle));

  // Numéro de colonne de chaque information, trouvé grâce au titre de la colonne.
  // (On cherche dans le texte brut : "No." est dans un modèle {{Tooltip}} que plain() effacerait.)
  const columnOf = (pattern) => header.findIndex((title) => pattern.test(title));
  const col = {
    entrant: columnOf(/^\s*Entrant/),
    car: columnOf(/^\s*Car\s*$/),
    number: columnOf(/No\./),
    driver: columnOf(/^\s*Drivers?/),
    rounds: columnOf(/^\s*Rounds/),
  };

  const entries = new Map(); // numéro -> voiture
  for (const row of rows) {
    const number = plain(row[col.number] ?? '');
    if (!/^\d+$/.test(number)) continue; // ligne sans numéro de voiture : on l'ignore

    const entrantCell = row[col.entrant];
    const driverCell = row[col.driver];

    if (!entries.has(number)) {
      const carModel = plain(row[col.car]);
      entries.set(number, {
        carNumber: number,
        category,
        carModel,
        carArticle: linkTarget(row[col.car]), // article Wikipedia du modèle (pour trouver une photo)
        team: plain(entrantCell),
        teamNationality: frenchCountry(flagOf(entrantCell)),
        color: brandColor(carModel),
        crew: [],
      });
    }

    const driverName = plain(driverCell);
    if (driverName) {
      entries.get(number).crew.push({
        name: driverName,
        nationality: frenchCountry(flagOf(driverCell)),
        rounds: parseRounds(row[col.rounds] ?? 'All'),
      });
    }
  }
  return [...entries.values()];
}

/** Lit le calendrier : [{ round, name, circuit, country }] */
function parseCalendar(wiki) {
  const grid = parseWikiTable(tableAfter(wiki, '== Calendar =='));
  const races = [];
  for (const row of grid) {
    // Après la ligne "Cancelled", le tableau liste les courses annulées : on s'arrête.
    if (/Cancelled/i.test(row.join(' '))) break;

    const round = Number(plain(row[0] ?? ''));
    if (Number.isInteger(round) && round > 0) {
      races.push({
        round,
        name: plain(row[1]),
        circuit: plain(row[2]),
        country: frenchCountry(flagOf(row[3])),
      });
    }
  }
  return races;
}

/**
 * Lit une case du tableau de classement (le résultat d'une voiture à une manche).
 * "3" → 3e ; "Ret" → abandon ; texte en gras → pole position ; vide / WD / DNA / EX → n'a pas couru (null).
 * @returns {{classPosition:number|null, status:string, pole:boolean}|null}
 */
function parseResultCell(cell) {
  const pole = /'''/.test(cell); // ''' = gras en wikitexte
  const value = plain(cell);

  if (!value || /^(WD|DNA|EX)$/i.test(value)) {
    return null;
  }
  if (/^\d+$/.test(value)) {
    return { classPosition: Number(value), status: 'FINISHED', pole };
  }
  const knownStatuses = { RET: 'RET', NC: 'NC', DSQ: 'DSQ', DNS: 'DNS' };
  const status = knownStatuses[value.toUpperCase()] ?? value.toUpperCase();
  return { classPosition: null, status, pole };
}

/**
 * Lit un tableau de classement du championnat.
 * Renvoie une Map : clé (nom du pilote ou numéro de voiture) -> { cells: [case manche 1, …], points: total }
 *
 * Structure d'une ligne : [Pos, Nom, Voiture, manche 1, …, manche N, Points]
 * @param {(key: string) => boolean} keyFilter garde seulement les lignes dont la clé est valide
 */
function parseStandings(wiki, heading, roundCount, keyFilter) {
  const standings = new Map();
  const rows = parseWikiTable(tableAfter(wiki, heading)).slice(1); // slice(1) : on saute l'en-tête

  for (const row of rows) {
    const key = plain(row[1] ?? '');
    if (row.length < 3 + roundCount || !keyFilter(key)) continue;
    standings.set(key, {
      cells: row.slice(3, 3 + roundCount),
      points: Number(plain(row[3 + roundCount])) || 0,
    });
  }
  return standings;
}

// ---------------------------------------------------------------------------
// Lecture de fiawec.com (horaires)
// ---------------------------------------------------------------------------

/**
 * Trouve tous les objets "SportsEvent" dans les blocs <script type="application/ld+json"> d'une page.
 * Ces blocs peuvent contenir des objets imbriqués : on les parcourt récursivement.
 */
function sportsEvents(html) {
  const events = [];

  function visit(node) {
    if (Array.isArray(node)) {
      node.forEach(visit);
    } else if (node && typeof node === 'object') {
      if (node['@type'] === 'SportsEvent' && node.startDate) {
        events.push(node);
      }
      Object.values(node).forEach(visit);
    }
  }

  const scriptPattern = /<script[^>]*application\/ld\+json[^>]*>([\s\S]*?)<\/script>/g;
  for (const match of html.matchAll(scriptPattern)) {
    try {
      visit(JSON.parse(match[1]));
    } catch {
      // bloc JSON-LD mal formé : on l'ignore
    }
  }
  return events;
}

/**
 * Nom officiel d'une session → session PitWall, ou null si on ne la garde pas.
 * On ne garde que les sessions Hypercar (elles fixent la date limite des pronostics).
 */
function mapSession(name) {
  const practice = name.match(/^Free Practice (\d)/);
  if (practice) return { ref: `FP${practice[1]}`, type: 'PRACTICE' };
  if (/^Qualifying - HYPERCAR/i.test(name)) return { ref: 'Q', type: 'QUALIFYING' };
  if (/^Hyperpole( \d)? - HYPERCAR/i.test(name)) return { ref: 'HP', type: 'HYPERPOLE' };
  if (/^Race\b/.test(name)) return { ref: 'R', type: 'RACE' };
  return null;
}

/**
 * Télécharge l'horaire de toutes les manches de la saison sur fiawec.com.
 * @returns {Promise<{slug: string, sessions: object[]}[]>} manches triées par date
 */
async function fetchTimetables(year) {
  // Chaque page de course contient des liens vers toutes les autres : on part de celle d'Imola.
  const firstPage = await getText(`${FIAWEC}/6-hours-of-imola-${year}`);
  const linkPattern = new RegExp(`/en/race/([a-z0-9-]+-${year})`, 'g');
  const allSlugs = [...firstPage.matchAll(linkPattern)].map((m) => m[1]);
  const slugs = [...new Set(allSlugs)].filter((s) => !/prologue|heures/.test(s));

  const races = [];
  for (const raceSlug of slugs) {
    await sleep(500); // on ménage le site
    const html = await getText(`${FIAWEC}/${raceSlug}`);
    const events = sportsEvents(html).filter((e) => !/Cancelled/i.test(e.eventStatus ?? ''));

    const sessions = new Map(); // ref -> session
    for (const event of events) {
      const session = mapSession(event.name);
      if (!session) continue;
      // Plusieurs Hyperpoles (au Mans) : on garde la dernière, c'est elle qui donne la pole.
      const previous = sessions.get(session.ref);
      if (!previous || event.startDate > previous.startAt) {
        sessions.set(session.ref, { ...session, startAt: new Date(event.startDate).toISOString() });
      }
    }

    if (sessions.has('R')) {
      const sorted = [...sessions.values()].sort((a, b) => a.startAt.localeCompare(b.startAt));
      races.push({ slug: raceSlug, sessions: sorted });
    }
  }

  // Tri des manches par date de course (la dernière session)
  races.sort((a, b) => a.sessions.at(-1).startAt.localeCompare(b.sessions.at(-1).startAt));
  return races;
}

// ---------------------------------------------------------------------------
// Assemblage
// ---------------------------------------------------------------------------

/** Barème à appliquer selon le nom de la course. */
function pointsScaleFor(raceName) {
  if (/24 Hours/.test(raceName)) return POINTS[24];
  if (/8 Hours|10 Hours|1812/.test(raceName)) return POINTS[8];
  return POINTS[6];
}

/** Total des points d'une voiture, sur toutes les manches ou seulement sur `rounds`. */
function carPoints(races, carNumber, rounds) {
  let total = 0;
  for (const race of races) {
    if (rounds && !rounds.includes(race.round)) continue;
    for (const result of race.results.R) {
      if (result.carNumber === carNumber) total += result.points;
    }
  }
  return total;
}

/**
 * Télécharge et assemble les données d'une saison.
 * @returns {Promise<{data: object, mismatches: string[]}>}
 *          mismatches = différences entre nos points recalculés et les totaux publiés (contrôle qualité)
 */
async function buildWecData(year) {
  // 1. Wikipedia : calendrier et engagés
  const wikiUrl = `https://en.wikipedia.org/w/index.php?title=${wikiTitle(year)}&action=raw`;
  const wiki = stripNoise(await getText(wikiUrl));
  const calendar = parseCalendar(wiki);
  const entries = [...parseEntries(wiki, 'HYPERCAR'), ...parseEntries(wiki, 'LMGT3')];

  // 2. fiawec.com : horaires
  const timetables = await fetchTimetables(year);
  if (timetables.length !== calendar.length) {
    throw new Error(`${timetables.length} pages de course sur fiawec.com pour ${calendar.length} manches au calendrier`);
  }

  // 3. Wikipedia : classements (résultats de chaque manche)
  const isDriverName = (key) => key && !/^(Pos|Driver)/.test(key);
  const driverStandings = new Map([
    ...parseStandings(wiki, "====Hypercar World Endurance Drivers' Championship====", calendar.length, isDriverName),
    ...parseStandings(wiki, '====FIA Endurance Trophy for LMGT3 Drivers====', calendar.length, isDriverName),
  ]);
  // Classement par voiture (LMGT3) : plus fiable que celui des pilotes quand les deux divergent.
  const carStandings = parseStandings(
    wiki, '====FIA Endurance Trophy for LMGT3 Teams====', calendar.length, (key) => /^\d+$/.test(key),
  );

  // 4. Résultats de chaque manche
  const races = calendar.map((race, i) => {
    const { sessions } = timetables[i];
    const raceStart = sessions.find((s) => s.ref === 'R').startAt;
    const scale = pointsScaleFor(race.name);

    // Le point de pole est donné en Hyperpole. Si elle est annulée (Fuji 2026), la grille vient
    // des qualifications : la pole compte pour les pronostics mais ne rapporte pas de point.
    const hasHyperpole = sessions.some((s) => s.ref === 'HP');
    const poleRef = hasHyperpole ? 'HP' : 'Q';
    const polePoints = hasHyperpole ? POLE_POINTS : 0;
    const results = { R: [], [poleRef]: [] };

    for (const entry of entries) {
      // Où lire le résultat de la voiture ?
      //  - LMGT3 : dans le classement par voiture ;
      //  - Hypercar (pas de classement par voiture publié) : sur la ligne d'un pilote présent à cette manche.
      let rawCells;
      if (carStandings.has(entry.carNumber)) {
        rawCells = [carStandings.get(entry.carNumber).cells[i]];
      } else {
        const crewThisRound = entry.crew.filter((d) => !d.rounds || d.rounds.includes(race.round));
        rawCells = crewThisRound.map((d) => driverStandings.get(d.name)?.cells[i]);
      }
      const cells = rawCells.filter(Boolean).map(parseResultCell).filter(Boolean);
      if (cells.length === 0) continue; // la voiture n'a pas couru cette manche

      const { classPosition, status } = cells[0];
      const pole = cells.some((c) => c.pole);
      let points = 0;
      if (classPosition) points += scale[classPosition - 1] ?? 0;
      if (pole) points += polePoints;

      results.R.push({ carNumber: entry.carNumber, classPosition, status, points });
      if (pole) {
        results[poleRef].push({ carNumber: entry.carNumber, classPosition: 1 });
      }
    }

    return { ...race, startAt: raceStart, sessions, results, source: `${FIAWEC}/${timetables[i].slug}` };
  });

  // 5. Contrôle : nos points recalculés doivent être égaux aux totaux publiés.
  //    Un écart vient en général d'une pénalité propre à un pilote, ou d'une erreur de la source.
  const mismatches = [];
  for (const [carNumber, { points }] of carStandings) {
    const computed = carPoints(races, carNumber, null);
    if (computed !== points) {
      mismatches.push(`voiture #${carNumber} : ${computed} calculés / ${points} publiés`);
    }
  }
  for (const entry of entries) {
    for (const driver of entry.crew) {
      const official = driverStandings.get(driver.name)?.points;
      const computed = carPoints(races, entry.carNumber, driver.rounds);
      if (official !== undefined && computed !== official) {
        mismatches.push(`${driver.name} (#${entry.carNumber}) : ${computed} calculés / ${official} publiés`);
      }
    }
  }

  // 6. Format final du fichier JSON (équipes et pilotes dédoublonnés grâce à une Map)
  const teams = new Map();
  for (const entry of entries) {
    const ref = slug(entry.team);
    teams.set(ref, { ref, name: entry.team, nationality: entry.teamNationality, color: entry.color });
  }

  const drivers = new Map();
  for (const entry of entries) {
    for (const member of entry.crew) {
      drivers.set(slug(member.name), {
        ref: `wec:${slug(member.name)}`,
        ...splitName(member.name),
        nationality: member.nationality,
      });
    }
  }

  const data = {
    season: year,
    generatedAt: new Date().toISOString(),
    sources: [`https://en.wikipedia.org/wiki/${wikiTitle(year)}`, `${FIAWEC}/…  (horaires JSON-LD)`],
    teams: [...teams.values()],
    drivers: [...drivers.values()],
    entries: entries.map((entry) => ({
      carNumber: entry.carNumber,
      category: entry.category,
      carModel: entry.carModel,
      carArticle: entry.carArticle,
      team: slug(entry.team),
      crew: entry.crew.map((member) => ({ driver: `wec:${slug(member.name)}`, rounds: member.rounds })),
    })),
    races,
  };
  return { data, mismatches };
}

/** Écrit les données dans db/data/wec-<année>.json et renvoie le chemin du fichier. */
function writeWecData(data) {
  const file = dataFile(data.season);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, `${JSON.stringify(data, null, 2)}\n`);
  return file;
}

/** Relit db/data/wec-<année>.json. */
function readWecData(year) {
  const file = dataFile(year);
  if (!fs.existsSync(file)) {
    throw new Error(`Fichier absent : ${file} (lancer npm run fetch:wec -- ${year})`);
  }
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

module.exports = { buildWecData, writeWecData, readWecData };
