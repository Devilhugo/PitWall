/**
 * sql.js — deux fonctions qui fabriquent des requêtes SQL courantes à notre place.
 *
 * ⚠️ Les noms de tables et de colonnes viennent TOUJOURS du code (jamais de l'utilisateur).
 * Les valeurs, elles, passent par $1, $2… pour éviter les injections SQL.
 */
const HttpError = require('./httpError');

/**
 * Fabrique un UPDATE qui ne modifie que les champs envoyés par le client ET autorisés.
 *
 * Exemple :
 *   buildUpdate('teams', 3, { name: 'Ferrari', hack: 'x' }, { name: 'name', color: 'color' })
 *   → UPDATE teams SET name = $1 WHERE id = $2 RETURNING *     avec ['Ferrari', 3]
 *   ('hack' est ignoré car il n'est pas dans la liste autorisée, 'color' car il n'est pas envoyé)
 *
 * @param {string} table nom de la table
 * @param {number} id identifiant de la ligne à modifier
 * @param {object} body données reçues (clés en camelCase, ex. firstName)
 * @param {Record<string,string>} allowed correspondance "clé reçue" -> "colonne SQL" (ex. firstName -> first_name)
 * @returns {{text: string, values: any[]}} requête prête pour query()
 */
function buildUpdate(table, id, body, allowed) {
  const setParts = [];
  const values = [];

  for (const key of Object.keys(allowed)) {
    if (body[key] === undefined) continue; // champ non envoyé : on n'y touche pas
    values.push(body[key]);
    const column = allowed[key];
    setParts.push(`${column} = $${values.length}`);
  }

  if (setParts.length === 0) {
    throw new HttpError(400, 'Aucun champ à mettre à jour');
  }

  values.push(id);
  return {
    text: `UPDATE ${table} SET ${setParts.join(', ')} WHERE id = $${values.length} RETURNING *`,
    values,
  };
}

/**
 * "Upsert" = insère la ligne si elle n'existe pas, sinon la met à jour.
 * La ligne existante est retrouvée grâce aux colonnes `conflict` (ex. ['season_id', 'round']).
 *
 * Détail important : la ligne n'est réécrite QUE si une valeur a vraiment changé.
 * Ainsi, réimporter des données identiques ne change pas `updated_at`,
 * et l'app mobile ne retélécharge rien lors de sa prochaine synchronisation.
 *
 * @param {object} db connexion (pool ou client de transaction)
 * @param {string} table nom de la table
 * @param {Record<string, unknown>} row colonnes SQL -> valeurs
 * @param {string[]} conflict colonnes qui identifient la ligne de façon unique
 * @returns {Promise<number>} id de la ligne (créée, modifiée ou inchangée)
 */
async function upsert(db, table, row, conflict) {
  const columns = Object.keys(row);
  const values = Object.values(row);
  const placeholders = columns.map((column, i) => `$${i + 1}`); // $1, $2, $3…
  const columnsToUpdate = columns.filter((column) => !conflict.includes(column));

  let onConflict;
  if (columnsToUpdate.length === 0) {
    onConflict = 'DO NOTHING';
  } else {
    const assignments = columnsToUpdate.map((c) => `${c} = EXCLUDED.${c}`).join(', ');
    const currentValues = columnsToUpdate.map((c) => `${table}.${c}`).join(', ');
    const newValues = columnsToUpdate.map((c) => `EXCLUDED.${c}`).join(', ');
    // "IS DISTINCT FROM" = "est différent de", en traitant correctement les NULL.
    onConflict = `DO UPDATE SET ${assignments}
       WHERE (${currentValues}) IS DISTINCT FROM (${newValues})`;
  }

  const insertResult = await db.query(
    `INSERT INTO ${table} (${columns.join(', ')}) VALUES (${placeholders.join(', ')})
     ON CONFLICT (${conflict.join(', ')}) ${onConflict} RETURNING id`,
    values,
  );
  if (insertResult.rows.length > 0) {
    return insertResult.rows[0].id;
  }

  // Rien n'a été écrit (la ligne était déjà à jour) : RETURNING ne renvoie rien, on relit l'id.
  const where = conflict.map((column, i) => `${column} = $${i + 1}`).join(' AND ');
  const whereValues = conflict.map((column) => row[column]);
  const selectResult = await db.query(`SELECT id FROM ${table} WHERE ${where}`, whereValues);
  return selectResult.rows[0].id;
}

module.exports = { buildUpdate, upsert };
