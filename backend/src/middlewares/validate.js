/**
 * Validation des entrées.
 */
const HttpError = require('../utils/httpError');

/** Vérifie la présence des champs obligatoires. Usage : requireBody('email', 'password') */
const requireBody = (...fields) => (req, _res, next) => {
  const missing = fields.filter((f) => req.body?.[f] === undefined || req.body[f] === '');
  if (missing.length) return next(new HttpError(400, `Champs manquants : ${missing.join(', ')}`));
  return next();
};

/** Convertit une valeur en entier strictement positif, ou lève une 400. */
function parseId(value, name = 'id') {
  const id = Number(value);
  if (!Number.isInteger(id) || id <= 0) throw new HttpError(400, `Paramètre ${name} invalide`);
  return id;
}

module.exports = { requireBody, parseId };
