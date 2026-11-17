/**
 * Inscription, connexion, rafraîchissement et déconnexion.
 */
const bcrypt = require('bcryptjs');
const { query } = require('../config/db');
const HttpError = require('../utils/httpError');
const tokens = require('../services/token.service');

const PUBLIC_USER_FIELDS = 'id, email, username, role, created_at';
const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
// Hash factice : on compare quand même un mot de passe si l'email est inconnu, pour que le
// temps de réponse ne révèle pas quels emails possèdent un compte (énumération d'utilisateurs).
const DUMMY_HASH = bcrypt.hashSync('pitwall-dummy-password', 12);

async function register(req, res) {
  const { email, username, password } = req.body;
  if (!EMAIL_REGEX.test(email)) throw new HttpError(400, 'Email invalide');
  if (String(password).length < 8) throw new HttpError(400, 'Le mot de passe doit faire au moins 8 caractères');

  const { rows: [user] } = await query(
    `INSERT INTO users (email, username, password_hash) VALUES ($1, $2, $3) RETURNING ${PUBLIC_USER_FIELDS}`,
    [email.trim(), username.trim(), await bcrypt.hash(password, 12)],
  );
  res.status(201).json({ user, ...(await tokens.issueTokenPair(user)) });
}

async function login(req, res) {
  const { email, password } = req.body;
  const { rows: [user] } = await query('SELECT * FROM users WHERE lower(email) = lower($1)', [email]);
  const valid = await bcrypt.compare(String(password), user?.password_hash ?? DUMMY_HASH);
  if (!user || !valid) throw new HttpError(401, 'Email ou mot de passe incorrect', 'BAD_CREDENTIALS');

  const { password_hash: _hidden, ...publicUser } = user;
  res.json({ user: publicUser, ...(await tokens.issueTokenPair(user)) });
}

async function refresh(req, res) {
  const { user, tokens: pair } = await tokens.rotateRefreshToken(req.body.refreshToken);
  res.json({ user, ...pair });
}

async function logout(req, res) {
  await tokens.revokeRefreshToken(req.body.refreshToken);
  res.status(204).end();
}

async function me(req, res) {
  const { rows: [user] } = await query(`SELECT ${PUBLIC_USER_FIELDS} FROM users WHERE id = $1`, [req.user.id]);
  if (!user) throw new HttpError(404, 'Utilisateur introuvable');
  res.json(user);
}

module.exports = { register, login, refresh, logout, me };
