/**
 * Helpers SQL génériques.
 */
const HttpError = require('./httpError');

/**
 * Construit une requête UPDATE partielle à partir d'une liste blanche de champs.
 * Seuls les champs autorisés ET présents dans `body` sont mis à jour.
 *
 * @param {string} table nom de table (constante du code, jamais une saisie utilisateur)
 * @param {number} id identifiant de la ligne
 * @param {object} body corps de la requête (clés camelCase)
 * @param {Record<string,string>} allowed correspondance clé camelCase -> colonne SQL
 */
function buildUpdate(table, id, body, allowed) {
  const keys = Object.keys(allowed).filter((k) => body[k] !== undefined);
  if (keys.length === 0) throw new HttpError(400, 'Aucun champ à mettre à jour');
  const sets = keys.map((k, i) => `${allowed[k]} = $${i + 1}`);
  return {
    text: `UPDATE ${table} SET ${sets.join(', ')} WHERE id = $${keys.length + 1} RETURNING *`,
    values: [...keys.map((k) => body[k]), id],
  };
}

/**
 * INSERT … ON CONFLICT DO UPDATE qui ne modifie la ligne QUE si une valeur a changé.
 * C'est essentiel pour la synchro incrémentale : réimporter des données identiques
 * ne touche pas updated_at, donc le mobile ne retélécharge rien.
 *
 * @param {object} db client pg (ou pool)
 * @param {string} table nom de table (constante du code)
 * @param {Record<string, unknown>} row colonnes SQL -> valeurs
 * @param {string[]} conflict colonnes de la contrainte d'unicité
 * @returns {Promise<number>} id de la ligne insérée, mise à jour ou inchangée
 */
async function upsert(db, table, row, conflict) {
  const cols = Object.keys(row);
  const values = Object.values(row);
  const updatable = cols.filter((c) => !conflict.includes(c));
  const placeholders = cols.map((_, i) => `$${i + 1}`);
  const changes = updatable.length
    ? `DO UPDATE SET ${updatable.map((c) => `${c} = EXCLUDED.${c}`).join(', ')}
       WHERE (${updatable.map((c) => `${table}.${c}`).join(', ')}) IS DISTINCT FROM (${updatable.map((c) => `EXCLUDED.${c}`).join(', ')})`
    : 'DO NOTHING';
  const { rows: [inserted] } = await db.query(
    `INSERT INTO ${table} (${cols.join(', ')}) VALUES (${placeholders.join(', ')})
     ON CONFLICT (${conflict.join(', ')}) ${changes} RETURNING id`,
    values,
  );
  if (inserted) return inserted.id;

  // Ligne déjà à jour : RETURNING ne renvoie rien, on relit son id.
  const where = conflict.map((c, i) => `${c} = $${i + 1}`).join(' AND ');
  const { rows: [existing] } = await db.query(`SELECT id FROM ${table} WHERE ${where}`, conflict.map((c) => row[c]));
  return existing.id;
}

module.exports = { buildUpdate, upsert };
