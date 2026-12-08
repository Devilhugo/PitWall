/**
 * auth.js — vérifie que l'utilisateur est connecté (et, si besoin, qu'il est administrateur).
 *
 * L'app mobile envoie son jeton de connexion ("access token" JWT) dans chaque requête :
 *     Authorization: Bearer eyJhbGciOi...
 *
 * Un "middleware" est une fonction (req, res, next) qui s'exécute AVANT le contrôleur :
 *  - next()      → tout va bien, on passe à la suite ;
 *  - next(err)   → on arrête et on renvoie l'erreur.
 */
const jwt = require('jsonwebtoken');
const config = require('../config/env');
const HttpError = require('../utils/httpError');

/** Refuse la requête (401) si le jeton est absent, invalide ou expiré. Sinon remplit req.user. */
function requireAuth(req, res, next) {
  // "Bearer abc123" → scheme = "Bearer", token = "abc123"
  const header = req.headers.authorization || '';
  const [scheme, token] = header.split(' ');
  if (scheme !== 'Bearer' || !token) {
    return next(new HttpError(401, 'Token manquant', 'TOKEN_MISSING'));
  }

  try {
    // On impose l'algorithme HS256 : un pirate ne peut pas envoyer un jeton "non signé" (alg: none).
    const payload = jwt.verify(token, config.jwt.accessSecret, { algorithms: ['HS256'] });
    // payload.sub = id de l'utilisateur, payload.role = 'user' ou 'admin' (voir token.service.js)
    req.user = { id: Number(payload.sub), role: payload.role };
    return next();
  } catch (err) {
    if (err.name === 'TokenExpiredError') {
      // L'app mobile reconnaît ce code et demande automatiquement un nouveau jeton.
      return next(new HttpError(401, 'Token expiré', 'TOKEN_EXPIRED'));
    }
    return next(new HttpError(401, 'Token invalide', 'TOKEN_INVALID'));
  }
}

/** À placer APRÈS requireAuth : réserve la route aux administrateurs (sinon 403). */
function requireAdmin(req, res, next) {
  if (!req.user || req.user.role !== 'admin') {
    return next(new HttpError(403, 'Réservé aux administrateurs'));
  }
  return next();
}

module.exports = { requireAuth, requireAdmin };
