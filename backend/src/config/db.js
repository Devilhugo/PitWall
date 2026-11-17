/**
 * Accès PostgreSQL : pool de connexions partagé + helper de transaction.
 */
const { Pool } = require('pg');
const config = require('./env');

const pool = new Pool({ connectionString: config.databaseUrl });

/** Exécute une requête paramétrée (les paramètres $1, $2… protègent des injections SQL). */
const query = (text, params) => pool.query(text, params);

/**
 * Exécute `work(client)` dans une transaction : COMMIT si tout se passe bien,
 * ROLLBACK si une erreur est levée. Le client est toujours rendu au pool.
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
