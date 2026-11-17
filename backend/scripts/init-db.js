/**
 * Initialise la base : schéma + données de référence + compte administrateur.
 * Usage : npm run db:init   (⚠️ efface toutes les données existantes)
 */
const fs = require('fs');
const path = require('path');
const bcrypt = require('bcryptjs');
const { pool } = require('../src/config/db');

const readSql = (file) => fs.readFileSync(path.join(__dirname, '../db', file), 'utf8');

async function main() {
  await pool.query(readSql('schema.sql'));
  await pool.query(readSql('seed.sql'));
  console.log('✔ Schéma et données de référence installés (lancer ensuite npm run import:all)');

  const { ADMIN_EMAIL, ADMIN_PASSWORD } = process.env;
  if (ADMIN_EMAIL && ADMIN_PASSWORD) {
    await pool.query(
      "INSERT INTO users (email, username, password_hash, role) VALUES ($1, 'admin', $2, 'admin')",
      [ADMIN_EMAIL, await bcrypt.hash(ADMIN_PASSWORD, 12)],
    );
    console.log(`✔ Administrateur créé : ${ADMIN_EMAIL}`);
  }
}

main()
  .catch((err) => { console.error('✘ Échec de l\'initialisation :', err.message); process.exitCode = 1; })
  .finally(() => pool.end());
