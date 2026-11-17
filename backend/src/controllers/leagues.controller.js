/**
 * Ligues de pronostics : création, adhésion par code, classement des membres.
 */
const crypto = require('crypto');
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { assignRanks } = require('../utils/ranking');

// 32 caractères sans ambiguïtés visuelles (pas de O/0, I/1). 256 % 32 = 0 → tirage sans biais.
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const MAX_CODE_ATTEMPTS = 5;

function generateCode(length = 6) {
  return Array.from(crypto.randomBytes(length), (byte) => CODE_ALPHABET[byte % CODE_ALPHABET.length]).join('');
}

/** Vérifie que l'utilisateur appartient à la ligue (sinon 403). Réutilisé par les pronostics. */
async function assertMember(leagueId, userId, db = { query }) {
  const { rows: [league] } = await db.query(
    `SELECT l.*, sr.code AS series FROM leagues l
       JOIN league_members m ON m.league_id = l.id AND m.user_id = $2
       JOIN series sr ON sr.id = l.series_id
      WHERE l.id = $1`,
    [leagueId, userId],
  );
  if (!league) throw new HttpError(403, 'Vous ne faites pas partie de cette ligue');
  return league;
}

async function listMine(req, res) {
  const { rows } = await query(
    `SELECT l.id, l.name, l.code, sr.code AS series, l.owner_id = $1 AS is_owner,
            (SELECT COUNT(*)::int FROM league_members WHERE league_id = l.id) AS member_count
       FROM leagues l
       JOIN league_members m ON m.league_id = l.id AND m.user_id = $1
       JOIN series sr ON sr.id = l.series_id
      ORDER BY l.created_at DESC`,
    [req.user.id],
  );
  res.json(rows);
}

async function create(req, res) {
  const { name, series } = req.body;
  const league = await withTransaction(async (client) => {
    // ON CONFLICT DO NOTHING : en cas de collision de code, on retente sans faire échouer la transaction.
    for (let attempt = 0; attempt < MAX_CODE_ATTEMPTS; attempt += 1) {
      const { rows: [created] } = await client.query(
        `INSERT INTO leagues (name, code, series_id, owner_id)
         SELECT $1, $2, id, $4 FROM series WHERE code = $3
         ON CONFLICT (code) DO NOTHING RETURNING *`,
        [name.trim(), generateCode(), series, req.user.id],
      );
      if (created) {
        await client.query('INSERT INTO league_members (league_id, user_id) VALUES ($1, $2)', [created.id, req.user.id]);
        return { ...created, series };
      }
      const { rowCount } = await client.query('SELECT 1 FROM series WHERE code = $1', [series]);
      if (!rowCount) throw new HttpError(400, 'Championnat inconnu (f1 ou wec attendu)');
    }
    throw new HttpError(503, 'Impossible de générer un code unique, réessayez');
  });
  res.status(201).json(league);
}

async function join(req, res) {
  const code = String(req.body.code).trim().toUpperCase();
  const { rows: [league] } = await query('SELECT * FROM leagues WHERE code = $1', [code]);
  if (!league) throw new HttpError(404, 'Aucune ligue avec ce code');
  await query(
    'INSERT INTO league_members (league_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING', [league.id, req.user.id],
  );
  res.json({ id: league.id, name: league.name, code: league.code });
}

async function leave(req, res) {
  const leagueId = parseId(req.params.id);
  await query('DELETE FROM league_members WHERE league_id = $1 AND user_id = $2', [leagueId, req.user.id]);
  res.status(204).end();
}

async function ranking(req, res) {
  const leagueId = parseId(req.params.id);
  const league = await assertMember(leagueId, req.user.id);
  const { rows } = await query(
    `SELECT u.id AS user_id, u.username,
            COALESCE(SUM(p.score), 0)::int AS points,
            COUNT(p.score)::int AS scored_predictions
       FROM league_members m
       JOIN users u ON u.id = m.user_id
       LEFT JOIN predictions p ON p.league_id = m.league_id AND p.user_id = m.user_id
      WHERE m.league_id = $1
      GROUP BY u.id, u.username
      ORDER BY points DESC, u.username`,
    [leagueId],
  );
  res.json({ league: { id: league.id, name: league.name, code: league.code, series: league.series }, ranking: assignRanks(rows, ['points']) });
}

module.exports = { listMine, create, join, leave, ranking, assertMember };
