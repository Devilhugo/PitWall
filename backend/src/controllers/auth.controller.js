/**
 * auth.controller.js — inscription, connexion, renouvellement du jeton, déconnexion, profil.
 *
 * Un "contrôleur" reçoit la requête (req), fait le travail, puis envoie la réponse (res).
 *
 * Après une inscription ou une connexion, le client reçoit deux jetons :
 *  - accessToken  : à envoyer dans chaque requête, valable 15 minutes ;
 *  - refreshToken : sert UNIQUEMENT à obtenir un nouvel accessToken quand il expire (valable 7 jours).
 * Toute la logique des jetons est dans services/token.service.js.
 */
const bcrypt = require('bcryptjs');
const { query } = require('../config/db');
const HttpError = require('../utils/httpError');
const tokens = require('../services/token.service');

// Colonnes qu'on peut renvoyer au client (surtout pas le mot de passe haché !)
const PUBLIC_USER_FIELDS = 'id, email, username, role, created_at';

// Vérification simple d'un email : "quelquechose@quelquechose.quelquechose"
const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// Coût du hachage bcrypt : plus il est élevé, plus il est lent (donc difficile à attaquer).
const BCRYPT_ROUNDS = 12;

// Astuce de sécurité : si l'email n'existe pas, on vérifie quand même un mot de passe contre ce faux hash.
// Ainsi la réponse prend le même temps, et un pirate ne peut pas deviner quels emails ont un compte.
const DUMMY_HASH = bcrypt.hashSync('pitwall-dummy-password', BCRYPT_ROUNDS);

/** POST /auth/register — crée un compte puis connecte directement l'utilisateur. */
async function register(req, res) {
  const { email, username, password } = req.body;

  if (!EMAIL_REGEX.test(email)) {
    throw new HttpError(400, 'Email invalide');
  }
  if (String(password).length < 8) {
    throw new HttpError(400, 'Le mot de passe doit faire au moins 8 caractères');
  }

  // On ne stocke jamais le mot de passe lui-même, seulement son "hash" (empreinte irréversible).
  const passwordHash = await bcrypt.hash(password, BCRYPT_ROUNDS);
  const result = await query(
    `INSERT INTO users (email, username, password_hash) VALUES ($1, $2, $3) RETURNING ${PUBLIC_USER_FIELDS}`,
    [email.trim(), username.trim(), passwordHash],
  );
  const user = result.rows[0];
  // Si l'email existe déjà, PostgreSQL lève une erreur 23505, traduite en 409 par errorHandler.js.

  const pair = await tokens.issueTokenPair(user);
  res.status(201).json({ user, accessToken: pair.accessToken, refreshToken: pair.refreshToken });
}

/** POST /auth/login — vérifie l'email et le mot de passe. */
async function login(req, res) {
  const { email, password } = req.body;

  const result = await query('SELECT * FROM users WHERE lower(email) = lower($1)', [email]);
  const user = result.rows[0];

  const hashToCheck = user ? user.password_hash : DUMMY_HASH;
  const passwordIsValid = await bcrypt.compare(String(password), hashToCheck);
  if (!user || !passwordIsValid) {
    // Même message dans les deux cas : on ne dit pas si c'est l'email ou le mot de passe qui est faux.
    throw new HttpError(401, 'Email ou mot de passe incorrect', 'BAD_CREDENTIALS');
  }

  // On retire le hash avant de renvoyer l'utilisateur.
  const publicUser = { ...user };
  delete publicUser.password_hash;

  const pair = await tokens.issueTokenPair(user);
  res.json({ user: publicUser, accessToken: pair.accessToken, refreshToken: pair.refreshToken });
}

/** POST /auth/refresh — échange un refreshToken contre une nouvelle paire de jetons. */
async function refresh(req, res) {
  const result = await tokens.rotateRefreshToken(req.body.refreshToken);
  res.json({ user: result.user, accessToken: result.tokens.accessToken, refreshToken: result.tokens.refreshToken });
}

/** POST /auth/logout — rend le refreshToken inutilisable. */
async function logout(req, res) {
  await tokens.revokeRefreshToken(req.body.refreshToken);
  res.status(204).end(); // 204 = succès, sans contenu
}

/** GET /auth/me — renvoie l'utilisateur connecté. */
async function me(req, res) {
  const result = await query(`SELECT ${PUBLIC_USER_FIELDS} FROM users WHERE id = $1`, [req.user.id]);
  const user = result.rows[0];
  if (!user) {
    throw new HttpError(404, 'Utilisateur introuvable');
  }
  res.json(user);
}

module.exports = { register, login, refresh, logout, me };
