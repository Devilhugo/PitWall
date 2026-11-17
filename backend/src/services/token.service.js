/**
 * Gestion des jetons :
 *  - access token JWT courte durée (15 min), signé HS256, envoyé à chaque requête ;
 *  - refresh token opaque longue durée (7 j), stocké haché en base, à usage unique.
 *
 * Rotation : chaque /auth/refresh révoque l'ancien refresh token et en émet un nouveau.
 * Détection de réutilisation : présenter un refresh token déjà révoqué signifie qu'il a
 * probablement été volé → toutes les sessions de l'utilisateur sont révoquées.
 */
const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const config = require('../config/env');
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');

const sha256 = (value) => crypto.createHash('sha256').update(value).digest('hex');

function signAccessToken(user) {
  return jwt.sign({ sub: String(user.id), role: user.role }, config.jwt.accessSecret, {
    algorithm: 'HS256',
    expiresIn: config.jwt.accessTtl,
  });
}

async function issueRefreshToken(userId, db = { query }) {
  const token = crypto.randomBytes(48).toString('hex');
  await db.query(
    'INSERT INTO refresh_tokens (user_id, token_hash, expires_at) VALUES ($1, $2, now() + make_interval(days => $3))',
    [userId, sha256(token), config.jwt.refreshTtlDays],
  );
  return token;
}

/** Émet la paire de jetons renvoyée au front après login, inscription ou refresh. */
async function issueTokenPair(user, db) {
  return { accessToken: signAccessToken(user), refreshToken: await issueRefreshToken(user.id, db) };
}

async function rotateRefreshToken(token) {
  // La transaction renvoie un "résultat" au lieu de lever une erreur, pour que la
  // révocation globale en cas de réutilisation soit bien COMMITée.
  const outcome = await withTransaction(async (client) => {
    const { rows } = await client.query(
      'SELECT * FROM refresh_tokens WHERE token_hash = $1 FOR UPDATE', [sha256(token)],
    );
    const stored = rows[0];
    if (!stored) return { error: 'invalid' };

    if (stored.revoked_at) {
      await client.query(
        'UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [stored.user_id],
      );
      return { error: 'reused' };
    }
    if (stored.expires_at < new Date()) return { error: 'expired' };

    await client.query('UPDATE refresh_tokens SET revoked_at = now() WHERE id = $1', [stored.id]);
    const { rows: [user] } = await client.query('SELECT id, email, username, role FROM users WHERE id = $1', [stored.user_id]);
    return { user, tokens: await issueTokenPair(user, client) };
  });

  const messages = {
    invalid: 'Refresh token invalide',
    reused: 'Refresh token déjà utilisé : toutes les sessions ont été révoquées',
    expired: 'Session expirée, veuillez vous reconnecter',
  };
  if (outcome.error) throw new HttpError(401, messages[outcome.error], 'REFRESH_INVALID');
  return outcome;
}

async function revokeRefreshToken(token) {
  await query('UPDATE refresh_tokens SET revoked_at = now() WHERE token_hash = $1 AND revoked_at IS NULL', [sha256(token)]);
}

module.exports = { issueTokenPair, rotateRefreshToken, revokeRefreshToken };
