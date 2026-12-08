/**
 * ranking.js — petits outils de classement, utilisés par les championnats et les ligues de pronostics.
 */

/**
 * Ajoute un champ `rank` à des lignes DÉJÀ triées, façon "compétition" : 1, 1, 3, 4…
 * Deux lignes qui ont les mêmes valeurs sur toutes les colonnes `keys` partagent le même rang,
 * et le rang suivant "saute" (il n'y a pas de 2e quand deux personnes sont 1res ex aequo).
 *
 * Exemple : points [10, 10, 4] avec keys = ['points'] → rangs [1, 1, 3]
 */
function assignRanks(rows, keys) {
  for (let index = 0; index < rows.length; index += 1) {
    const row = rows[index];
    const previous = rows[index - 1];

    let tiedWithPrevious = false;
    if (previous) {
      tiedWithPrevious = keys.every((key) => previous[key] === row[key]);
    }

    if (tiedWithPrevious) {
      row.rank = previous.rank;
    } else {
      row.rank = index + 1;
    }
  }
  return rows;
}

/** Compte combien de fois chaque position apparaît : [1, 3, 1] → Map { 1 => 2, 3 => 1 } */
function countPositions(positions) {
  const counts = new Map();
  for (const position of positions) {
    counts.set(position, (counts.get(position) || 0) + 1);
  }
  return counts;
}

/**
 * Départage des ex aequo selon la règle FIA ("countback") :
 * celui qui a le plus de victoires passe devant ; si égalité, le plus de 2es places ; etc.
 *
 * Renvoie un nombre comme le veut Array.sort :
 *   < 0 si `a` doit être devant `b`, > 0 si `a` doit être derrière, 0 si parfaitement égaux.
 *
 * @param {number[]} a positions obtenues par le premier (dans n'importe quel ordre)
 * @param {number[]} b positions obtenues par le second
 */
function compareCountback(a, b) {
  const countsA = countPositions(a);
  const countsB = countPositions(b);
  const worstPosition = Math.max(0, ...a, ...b);

  for (let position = 1; position <= worstPosition; position += 1) {
    const timesA = countsA.get(position) || 0;
    const timesB = countsB.get(position) || 0;
    if (timesA !== timesB) {
      // Celui qui a obtenu cette position plus souvent passe devant.
      return timesB - timesA;
    }
  }
  return 0;
}

/**
 * Regroupe des lignes selon une clé, en gardant l'ordre d'apparition.
 * Exemple : groupBy(résultats, (r) => r.category) → Map { 'HYPERCAR' => [...], 'LMGT3' => [...] }
 */
function groupBy(rows, keyFn) {
  const groups = new Map();
  for (const row of rows) {
    const key = keyFn(row);
    if (!groups.has(key)) {
      groups.set(key, []);
    }
    groups.get(key).push(row);
  }
  return groups;
}

module.exports = { assignRanks, compareCountback, groupBy };
