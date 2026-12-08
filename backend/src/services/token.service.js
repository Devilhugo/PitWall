/**
 * token.service.js — création et vérification des jetons de connexion.
 *
 * Deux jetons :
 *  - ACCESS TOKEN (JWT) : prouve qui on est, envoyé à chaque requête. Durée courte (15 min) :
 *    s'il est volé, il ne sert pas longtemps. Il est "signé" avec une clé secrète : impossible
 *    de le modifier sans que le serveur s'en aperçoive.
 *  - REFRESH TOKEN : un long texte aléatoire (7 jours) qui sert uniquement à obtenir un
 *    nouvel access token. En base, on ne stocke que son empreinte SHA-256 (comme un mot de passe).
 *
 * Sécurité supplémentaire ("rotation") : chaque refresh token ne sert qu'UNE fois.
 * Si quelqu'un présente un refresh token déjà utilisé, c'est probablement un vol :
 * on déconnecte alors toutes les sessions de cet utilisateur.
 */
const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const config = require('../config/env');
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');

/** Empreinte SHA-256 d'un texte (irréversible). */
function sha256(value) {
  return crypto.createHash('sha256').update(value).digest('hex');
}

/** Crée un access token JWT contenant l'id (sub) et le rôle de l'utilisateur. */
function signAccessToken(user) {
  const payload = { sub: String(user.id), role: user.role };
  return jwt.sign(payload, config.jwt.accessSecret, {
    algorithm: 'HS256',
    expiresIn: config.jwt.accessTtl,
  });
}

/** Crée un refresh token aléatoire, enregistre son empreinte en base et le renvoie. */
async function issueRefreshToken(userId, db = { query }) {
  const token = crypto.randomBytes(48).toString('hex'); // 96 caractères aléatoires
  await db.query(
    'INSERT INTO refresh_tokens (user_id, token_hash, expires_at) VALUES ($1, $2, now() + make_interval(days => $3))',
    [userId, sha256(token), config.jwt.refreshTtlDays],
  );
  return token;
}

/** Crée la paire { accessToken, refreshToken } renvoyée après connexion, inscription ou refresh. */
async function issueTokenPair(user, db) {
  const accessToken = signAccessToken(user);
  const refreshToken = await issueRefreshToken(user.id, db);
  return { accessToken, refreshToken };
}

// Messages d'erreur pour chaque problème possible de refresh token
const REFRESH_ERRORS = {
  invalid: 'Refresh token invalide',
  reused: 'Refresh token déjà utilisé : toutes les sessions ont été révoquées',
  expired: 'Session expirée, veuillez vous reconnecter',
};

/**
 * Échange un refresh token contre une nouvelle paire de jetons (l'ancien est révoqué).
 * @returns {Promise<{user: object, tokens: {accessToken: string, refreshToken: string}}>}
 */
async function rotateRefreshToken(token) {
  // Attention : dans la transaction on RENVOIE l'erreur au lieu de la lever.
  // Lever une erreur annulerait la transaction… y compris la déconnexion de toutes les sessions
  // en cas de vol, qu'on veut justement enregistrer.
  const outcome = await withTransaction(async (client) => {
    // FOR UPDATE verrouille la ligne : deux requêtes simultanées ne peuvent pas utiliser le même jeton.
    const found = await client.query('SELECT * FROM refresh_tokens WHERE token_hash = $1 FOR UPDATE', [sha256(token)]);
    const stored = found.rows[0];

    if (!stored) {
      return { error: 'invalid' };
    }

    if (stored.revoked_at) {
      // Jeton déjà utilisé → suspicion de vol → on révoque toutes les sessions de l'utilisateur.
      await client.query(
        'UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL',
        [stored.user_id],
      );
      return { error: 'reused' };
    }

    if (stored.expires_at < new Date()) {
      return { error: 'expired' };
    }

    // Tout va bien : on révoque l'ancien jeton et on en émet de nouveaux.
    await client.query('UPDATE refresh_tokens SET revoked_at = now() WHERE id = $1', [stored.id]);
    const userQuery = await client.query('SELECT id, email, username, role FROM users WHERE id = $1', [stored.user_id]);
    const user = userQuery.rows[0];
    const tokens = await issueTokenPair(user, client);
    return { user, tokens };
  });

  if (outcome.error) {
    throw new HttpError(401, REFRESH_ERRORS[outcome.error], 'REFRESH_INVALID');
  }
  return outcome;
}

/** Déconnexion : rend le refresh token inutilisable. */
async function revokeRefreshToken(token) {
  await query(
    'UPDATE refresh_tokens SET revoked_at = now() WHERE token_hash = $1 AND revoked_at IS NULL',
    [sha256(token)],
  );
}

module.exports = { issueTokenPair, rotateRefreshToken, revokeRefreshToken };
