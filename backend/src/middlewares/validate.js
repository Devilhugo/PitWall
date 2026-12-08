/**
 * validate.js — vérifications simples des données reçues.
 */
const HttpError = require('../utils/httpError');

/**
 * Crée un middleware qui vérifie que les champs indiqués sont présents dans le corps de la requête.
 * Utilisation dans les routes :   requireBody('email', 'password')
 * Réponse si un champ manque :     400 "Champs manquants : password"
 */
function requireBody(...fields) {
  return function checkBody(req, res, next) {
    const body = req.body || {};
    const missing = fields.filter((field) => body[field] === undefined || body[field] === '');
    if (missing.length > 0) {
      return next(new HttpError(400, `Champs manquants : ${missing.join(', ')}`));
    }
    return next();
  };
}

/**
 * Convertit une valeur en identifiant (entier strictement positif), sinon erreur 400.
 * Exemple : parseId('12') → 12   |   parseId('abc') → erreur "Paramètre id invalide"
 */
function parseId(value, name = 'id') {
  const id = Number(value);
  if (!Number.isInteger(id) || id <= 0) {
    throw new HttpError(400, `Paramètre ${name} invalide`);
  }
  return id;
}

module.exports = { requireBody, parseId };
