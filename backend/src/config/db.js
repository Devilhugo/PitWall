/**
 * db.js — connexion à la base PostgreSQL.
 *
 * Un "pool" garde quelques connexions ouvertes et les réutilise : c'est bien plus rapide
 * que d'ouvrir une nouvelle connexion à chaque requête.
 */
const { Pool } = require('pg');
const config = require('./env');

const pool = new Pool({ connectionString: config.databaseUrl });

/**
 * Exécute une requête SQL.
 * Les valeurs sont passées à part ($1, $2…) et jamais collées dans le texte SQL :
 * c'est ce qui protège contre les injections SQL.
 *
 * Exemple : query('SELECT * FROM users WHERE id = $1', [42])
 */
function query(text, params) {
  return pool.query(text, params);
}

/**
 * Exécute plusieurs requêtes "en bloc" (une transaction) : soit tout réussit, soit rien n'est enregistré.
 *
 * `work` est une fonction qui reçoit une connexion `client` et fait ses requêtes avec client.query(...).
 *  - si `work` se termine normalement → COMMIT (on enregistre tout) ;
 *  - si `work` lève une erreur        → ROLLBACK (on annule tout), puis l'erreur est relancée.
 * Dans tous les cas, la connexion est rendue au pool à la fin.
 */
async function withTransaction(work) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const result = await work(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
}

module.exports = { pool, query, withTransaction };
