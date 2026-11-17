/**
 * Middlewares d'authentification JWT.
 * Le front envoie l'access token dans l'en-tête : Authorization: Bearer <token>
 */
const jwt = require('jsonwebtoken');
const config = require('../config/env');
const HttpError = require('../utils/httpError');

function requireAuth(req, _res, next) {
  const [scheme, token] = (req.headers.authorization || '').split(' ');
  if (scheme !== 'Bearer' || !token) return next(new HttpError(401, 'Token manquant', 'TOKEN_MISSING'));

  try {
    // L'algorithme est imposé pour bloquer les attaques par substitution d'algorithme ("alg: none").
    const payload = jwt.verify(token, config.jwt.accessSecret, { algorithms: ['HS256'] });
    req.user = { id: Number(payload.sub), role: payload.role };
    return next();
  } catch (err) {
    const expired = err.name === 'TokenExpiredError';
    return next(new HttpError(401, expired ? 'Token expiré' : 'Token invalide', expired ? 'TOKEN_EXPIRED' : 'TOKEN_INVALID'));
  }
}

/** À placer après requireAuth : réserve la route aux administrateurs. */
function requireAdmin(req, _res, next) {
  if (req.user?.role !== 'admin') return next(new HttpError(403, 'Réservé aux administrateurs'));
  return next();
}

module.exports = { requireAuth, requireAdmin };
