/**
 * standings.service.js — calcule les classements des championnats à partir des résultats.
 *
 * - F1  : un seul classement (groupe "OVERALL").
 * - WEC : un classement par catégorie (HYPERCAR, LMGT3).
 *
 * Règles :
 *  - Égalité de points : on départage avec la règle FIA ("countback") : le plus de victoires,
 *    puis le plus de 2es places, etc. (en course principale, et dans la catégorie en WEC).
 *  - Pilotes : on ne compte que les manches où le pilote était réellement dans la voiture
 *    (colonne entry_drivers.rounds). Sinon, un pilote engagé seulement aux 24 Heures du Mans
 *    recevrait les points de toute la saison de la voiture.
 *  - Équipes : un résultat compte pour l'écurie du moment (results.team_id), utile en cas de transfert.
 *  - WEC, pilotes : comme sur le site officiel, les pilotes d'une même voiture qui ont EXACTEMENT
 *    le même bilan sont réunis sur une seule ligne ("équipage") : "#8 · Buemi, Hartley, Hirakawa".
 *    Un pilote qui a manqué une manche a un bilan différent : il a sa propre ligne, avec le même numéro.
 */
const { query } = require('../config/db');
const { assignRanks, groupBy, compareCountback } = require('../utils/ranking');

// Partie commune des requêtes : résultats des sessions qui rapportent des points (course et sprint).
const BASE_FROM = `
  FROM results r
  JOIN sessions s   ON s.id = r.session_id AND s.type IN ('RACE', 'SPRINT')
  JOIN races ra     ON ra.id = s.race_id
  JOIN seasons se   ON se.id = ra.season_id
  JOIN series sr    ON sr.id = se.series_id
  JOIN entries e    ON e.id = r.entry_id
  JOIN teams t      ON t.id = COALESCE(r.team_id, e.team_id)
  LEFT JOIN categories c ON c.id = e.category_id`;

// Colonnes calculées communes :
//  - points       : total des points ;
//  - wins         : nombre de victoires en course ;
//  - finishes     : liste des positions obtenues en course (voitures classées), pour le départage ;
//  - round_points : [[manche, points], …] pour afficher le détail manche par manche.
const AGGREGATES = `
  SUM(r.points)::float AS points,
  (COUNT(*) FILTER (WHERE COALESCE(r.class_position, r.position) = 1 AND s.type = 'RACE'))::int AS wins,
  COALESCE(array_agg(COALESCE(r.class_position, r.position))
           FILTER (WHERE s.type = 'RACE' AND r.status = 'FINISHED' AND COALESCE(r.class_position, r.position) IS NOT NULL), '{}') AS finishes,
  json_agg(json_build_array(ra.round, r.points::float)) AS round_points`;

// Une requête par type de classement. $1 = championnat ('f1' ou 'wec'), $2 = année.
const QUERIES = {
  drivers: `
    SELECT d.id, d.first_name || ' ' || d.last_name AS name, string_agg(DISTINCT t.name, ', ') AS team,
           (array_agg(t.color ORDER BY ra.round DESC))[1] AS color,
           string_agg(DISTINCT e.car_number, ', ') AS car_number,
           c.code AS category, ${AGGREGATES}
    ${BASE_FROM}
    JOIN entry_drivers ed ON ed.entry_id = e.id AND (ed.rounds IS NULL OR ra.round = ANY (ed.rounds))
    JOIN drivers d        ON d.id = ed.driver_id
    WHERE sr.code = $1 AND se.year = $2
    GROUP BY d.id, c.code`,
  teams: `
    SELECT t.id, t.name, t.color, c.code AS category,
           string_agg(DISTINCT e.car_number, ', ') AS car_number, ${AGGREGATES}
    ${BASE_FROM}
    WHERE sr.code = $1 AND se.year = $2
    GROUP BY t.id, c.code`,
};

// Liste des manches de la saison (pour les en-têtes de colonnes).
const ROUNDS_QUERY = `
  SELECT ra.round, ra.name FROM races ra
    JOIN seasons se ON se.id = ra.season_id JOIN series sr ON sr.id = se.series_id
   WHERE sr.code = $1 AND se.year = $2 ORDER BY ra.round`;

/**
 * Additionne les points par manche (la course et le sprint d'un même week-end s'ajoutent).
 * [[1, 25], [1, 8], [2, 18]] → { "1": 33, "2": 18 }
 */
function sumByRound(pairs) {
  const byRound = {};
  for (const [round, points] of pairs) {
    byRound[round] = (byRound[round] || 0) + points;
  }
  return byRound;
}

/**
 * WEC : réunit sur une ligne les pilotes d'une même voiture qui ont exactement le même bilan.
 * La ligne obtenue garde le format d'une ligne pilote :
 *   name    = "Sébastien Buemi, Brendon Hartley"
 *   drivers = [{ id, name }, …]  (le détail)
 *   id      = id du premier pilote
 */
function groupCrews(rows) {
  const crews = new Map();
  for (const row of rows) {
    // Deux pilotes vont ensemble si : même voiture, mêmes points, mêmes places, mêmes points par manche.
    const key = [row.car_number, row.points, row.countback, JSON.stringify(row.round_points)].join('|');
    const driver = { id: row.id, name: row.name };

    if (crews.has(key)) {
      crews.get(key).drivers.push(driver);
    } else {
      crews.set(key, { ...row, drivers: [driver] });
    }
  }

  const result = [];
  for (const crew of crews.values()) {
    result.push({
      ...crew,
      name: crew.drivers.map((d) => d.name).join(', '),
      id: crew.drivers[0].id,
    });
  }
  return result;
}

/** Ordre du classement : plus de points d'abord, puis départage FIA, puis ordre alphabétique. */
function compareStandings(a, b) {
  if (b.points !== a.points) {
    return b.points - a.points;
  }
  const countback = compareCountback(a.finishes, b.finishes);
  if (countback !== 0) {
    return countback;
  }
  return a.name.localeCompare(b.name);
}

/**
 * Calcule un classement complet.
 * @param {'f1'|'wec'} series
 * @param {number} year
 * @param {'drivers'|'teams'} type
 */
async function getStandings(series, year, type) {
  const [standingsQuery, roundsQuery] = await Promise.all([
    query(QUERIES[type], [series, year]),
    query(ROUNDS_QUERY, [series, year]),
  ]);

  // Préparation de chaque ligne :
  //  - round_points devient { manche: points } ;
  //  - countback = positions triées sous forme de texte ("1,1,3"), pour repérer les égalités parfaites.
  const prepared = standingsQuery.rows.map((row) => {
    const sortedFinishes = [...row.finishes].sort((x, y) => x - y);
    return {
      ...row,
      round_points: sumByRound(row.round_points),
      countback: sortedFinishes.join(','),
    };
  });

  // Un groupe par catégorie (WEC), ou un seul groupe "OVERALL" (F1).
  prepared.sort((a, b) => (a.category || '').localeCompare(b.category || ''));
  const groups = groupBy(prepared, (row) => row.category || 'OVERALL');

  const showCrews = series === 'wec' && type === 'drivers';

  const resultGroups = [];
  for (const [category, rows] of groups) {
    const lines = showCrews ? groupCrews(rows) : rows;
    lines.sort(compareStandings);
    // Même rang uniquement si les points ET les places sont identiques.
    assignRanks(lines, ['points', 'countback']);

    // On retire les colonnes de travail avant de renvoyer.
    const standings = lines.map((line) => {
      const clean = { ...line };
      delete clean.finishes;
      delete clean.countback;
      return clean;
    });
    resultGroups.push({ category, standings });
  }

  return {
    series,
    year,
    type,
    grouping: showCrews ? 'crew' : 'single',
    rounds: roundsQuery.rows,
    groups: resultGroups,
  };
}

module.exports = { getStandings, groupCrews, STANDING_TYPES: Object.keys(QUERIES) };
