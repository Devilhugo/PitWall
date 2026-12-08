/**
 * init-db.js — (ré)initialise la base de données.
 *
 * Usage : npm run db:init        ⚠️ EFFACE toutes les données existantes !
 *
 * Étapes :
 *  1. db/schema.sql : supprime puis recrée toutes les tables ;
 *  2. db/seed.sql   : données de référence (championnats F1 et WEC, catégories) ;
 *  3. crée le compte administrateur décrit dans .env (ADMIN_EMAIL / ADMIN_PASSWORD).
 * Ensuite, lancer `npm run import:all` pour charger les courses.
 */
const fs = require('fs');
const path = require('path');
const bcrypt = require('bcryptjs');
const { pool } = require('../src/config/db');

function readSql(fileName) {
  return fs.readFileSync(path.join(__dirname, '../db', fileName), 'utf8');
}

async function main() {
  await pool.query(readSql('schema.sql'));
  await pool.query(readSql('seed.sql'));
  console.log('✔ Schéma et données de référence installés (lancer ensuite npm run import:all)');

  const email = process.env.ADMIN_EMAIL;
  const password = process.env.ADMIN_PASSWORD;
  if (email && password) {
    const passwordHash = await bcrypt.hash(password, 12);
    await pool.query(
      "INSERT INTO users (email, username, password_hash, role) VALUES ($1, 'admin', $2, 'admin')",
      [email, passwordHash],
    );
    console.log(`✔ Administrateur créé : ${email}`);
  }
}

main()
  .catch((err) => {
    console.error('✘ Échec de l\'initialisation :', err.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
