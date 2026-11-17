/**
 * Calcul des classements des championnats à partir des résultats.
 * F1 : un seul groupe ("OVERALL"). WEC : un classement par catégorie.
 *
 * Départage des égalités (règle FIA, "countback") : à points égaux, on compare le nombre de
 * victoires, puis de 2es places, de 3es places, etc. (en course principale, dans la catégorie en WEC).
 * Pilotes : seules les manches réellement disputées dans la voiture comptent (entry_drivers.rounds),
 * sinon un 3e pilote engagé aux seules 24 Heures du Mans hériterait des points de toute la saison.
 * Équipes : un résultat compte pour l'écurie du moment (results.team_id), utile en cas de transfert.
 *
 * WEC, pilotes : comme sur le site officiel, les pilotes d'une même voiture ayant exactement le même
 * bilan sont regroupés en un "équipage" sur une seule ligne (#8 · Buemi, Hartley, Hirakawa). Un pilote
 * qui a manqué une manche a un bilan différent : il apparaît sur sa propre ligne, avec le même numéro.
 */
const { query } = require('../config/db');
const { assignRanks, groupBy, compareCountback } = require('../utils/ranking');

// Seules les manches qui distribuent des points sont prises en compte.
const BASE_FROM = `
  FROM results r
  JOIN sessions s   ON s.id = r.session_id AND s.type IN ('RACE', 'SPRINT')
  JOIN races ra     ON ra.id = s.race_id
  JOIN seasons se   ON se.id = ra.season_id
  JOIN series sr    ON sr.id = se.series_id
  JOIN entries e    ON e.id = r.entry_id
  JOIN teams t      ON t.id = COALESCE(r.team_id, e.team_id)
  LEFT JOIN categories c ON c.id = e.category_id`;

// finishes : positions obtenues en course principale (classés uniquement), pour le départage.
// round_points : points de chaque résultat avec sa manche, pour le détail par manche.
const AGGREGATES = `
  SUM(r.points)::float AS points,
  (COUNT(*) FILTER (WHERE COALESCE(r.class_position, r.position) = 1 AND s.type = 'RACE'))::int AS wins,
  COALESCE(array_agg(COALESCE(r.class_position, r.position))
           FILTER (WHERE s.type = 'RACE' AND r.status = 'FINISHED' AND COALESCE(r.class_position, r.position) IS NOT NULL), '{}') AS finishes,
  json_agg(json_build_array(ra.round, r.points::float)) AS round_points`;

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

const ROUNDS_QUERY = `
  SELECT ra.round, ra.name FROM races ra
    JOIN seasons se ON se.id = ra.season_id JOIN series sr ON sr.id = se.series_id
   WHERE sr.code = $1 AND se.year = $2 ORDER BY ra.round`;

/** [[manche, points], …] -> { "1": 25, "2": 1, … } (course + sprint additionnés). */
function sumByRound(pairs) {
  const byRound = {};
  for (const [round, points] of pairs) byRound[round] = (byRound[round] ?? 0) + points;
  return byRound;
}

/**
 * Regroupe en équipages les pilotes d'une même voiture au bilan identique (fonction pure).
 * La ligne d'équipage garde le format d'une ligne pilote : `name` liste les pilotes, `drivers` les détaille.
 */
function groupCrews(rows) {
  const crews = new Map();
  for (const row of rows) {
    const key = [row.car_number, row.points, row.countback, JSON.stringify(row.round_points)].join('|');
    const crew = crews.get(key);
    if (crew) crew.drivers.push({ id: row.id, name: row.name });
    else crews.set(key, { ...row, drivers: [{ id: row.id, name: row.name }] });
  }
  return [...crews.values()].map((crew) => ({
    ...crew,
    name: crew.drivers.map((d) => d.name).join(', '),
    id: crew.drivers[0].id,
  }));
}

async function getStandings(series, year, type) {
  const [{ rows }, { rows: rounds }] = await Promise.all([query(QUERIES[type], [series, year]), query(ROUNDS_QUERY, [series, year])]);
  const prepared = rows.map((row) => ({
    ...row,
    round_points: sumByRound(row.round_points),
    countback: [...row.finishes].sort((x, y) => x - y).join(','),
  }));
  const groups = groupBy(
    prepared.sort((a, b) => (a.category ?? '').localeCompare(b.category ?? '')),
    (row) => row.category ?? 'OVERALL',
  );
  const crews = series === 'wec' && type === 'drivers';

  return {
    series,
    year,
    type,
    grouping: crews ? 'crew' : 'single',
    rounds,
    groups: [...groups].map(([category, standings]) => {
      const lines = crews ? groupCrews(standings) : standings;
      const sorted = lines.sort((a, b) => b.points - a.points || compareCountback(a.finishes, b.finishes) || a.name.localeCompare(b.name));
      // Rang partagé seulement si points ET countback sont identiques.
      const ranked = assignRanks(sorted, ['points', 'countback']);
      return { category, standings: ranked.map(({ finishes, countback, ...row }) => row) };
    }),
  };
}

module.exports = { getStandings, groupCrews, STANDING_TYPES: Object.keys(QUERIES) };
