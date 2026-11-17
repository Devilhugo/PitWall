/**
 * Outils de classement réutilisés par les championnats et les ligues de pronostics.
 */

/**
 * Attribue un rang "compétition" (1, 1, 3…) à des lignes DÉJÀ triées :
 * deux lignes égales sur toutes les clés `keys` partagent le même rang.
 */
function assignRanks(rows, keys) {
  rows.forEach((row, index) => {
    const previous = rows[index - 1];
    const tied = previous && keys.every((k) => previous[k] === row[k]);
    row.rank = tied ? previous.rank : index + 1;
  });
  return rows;
}

/**
 * Départage FIA ("countback") : meilleur nombre de 1res places, puis de 2es, etc.
 * Renvoie < 0 si `a` doit être devant `b`, > 0 si derrière, 0 si parfaitement égaux.
 * @param {number[]} a positions obtenues (ordre quelconque)
 * @param {number[]} b
 */
function compareCountback(a, b) {
  const count = (positions) => positions.reduce((acc, p) => acc.set(p, (acc.get(p) ?? 0) + 1), new Map());
  const ca = count(a);
  const cb = count(b);
  const worst = Math.max(0, ...a, ...b);
  for (let position = 1; position <= worst; position += 1) {
    const diff = (cb.get(position) ?? 0) - (ca.get(position) ?? 0);
    if (diff !== 0) return diff;
  }
  return 0;
}

/** Regroupe des lignes selon une clé, en conservant l'ordre d'apparition. */
function groupBy(rows, keyFn) {
  const groups = new Map();
  for (const row of rows) {
    const key = keyFn(row);
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(row);
  }
  return groups;
}

module.exports = { assignRanks, compareCountback, groupBy };
