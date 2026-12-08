/**
 * env.js — lit la configuration dans le fichier .env (voir .env.example).
 *
 * Si un réglage obligatoire manque (adresse de la base, secret JWT), le serveur refuse de démarrer
 * avec un message clair, plutôt que de planter plus tard de façon incompréhensible.
 */
require('dotenv').config(); // copie le contenu de .env dans process.env

/** Renvoie la variable d'environnement `name`, ou arrête tout si elle est absente. */
function required(name) {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Variable d'environnement manquante : ${name}`);
  }
  return value;
}

module.exports = {
  // Port HTTP du serveur (3000 si rien n'est précisé)
  port: Number(process.env.PORT) || 3000,

  // Adresse de la base PostgreSQL, ex. postgres://pitwall:pitwall@localhost:5432/pitwall
  databaseUrl: required('DATABASE_URL'),

  jwt: {
    // Clé secrète qui sert à signer les jetons de connexion
    accessSecret: required('JWT_ACCESS_SECRET'),
    // Durée de vie du jeton d'accès ("15m" = 15 minutes)
    accessTtl: process.env.JWT_ACCESS_TTL || '15m',
    // Durée de vie du jeton de rafraîchissement, en jours
    refreshTtlDays: Number(process.env.JWT_REFRESH_TTL_DAYS) || 7,
  },
};
