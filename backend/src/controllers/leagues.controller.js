/**
 * leagues.controller.js — ligues de pronostics entre amis.
 *
 * Fonctionnement :
 *  1. quelqu'un crée une ligue (F1 ou WEC) → un code d'invitation de 6 caractères est généré ;
 *  2. ses amis rejoignent la ligue avec ce code ;
 *  3. chacun pronostique les courses, et le classement de la ligue additionne les points.
 */
const crypto = require('crypto');
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { assignRanks } = require('../utils/ranking');

// 32 caractères faciles à lire : pas de O/0 ni de I/1 qu'on confond.
// (256 est un multiple de 32, donc chaque caractère a exactement la même chance d'être tiré.)
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const CODE_LENGTH = 6;
const MAX_CODE_ATTEMPTS = 5;

/** Tire un code au hasard, ex. "K7MQ2X". */
function generateCode() {
  const randomBytes = crypto.randomBytes(CODE_LENGTH); // générateur aléatoire sûr
  let code = '';
  for (const byte of randomBytes) {
    code += CODE_ALPHABET[byte % CODE_ALPHABET.length];
  }
  return code;
}

/**
 * Vérifie que l'utilisateur fait partie de la ligue, sinon erreur 403.
 * Renvoie la ligue (avec son championnat dans `series`). Aussi utilisé par les pronostics.
 */
async function assertMember(leagueId, userId, db = { query }) {
  const result = await db.query(
    `SELECT l.*, sr.code AS series FROM leagues l
       JOIN league_members m ON m.league_id = l.id AND m.user_id = $2
       JOIN series sr ON sr.id = l.series_id
      WHERE l.id = $1`,
    [leagueId, userId],
  );
  const league = result.rows[0];
  if (!league) {
    throw new HttpError(403, 'Vous ne faites pas partie de cette ligue');
  }
  return league;
}

/** GET /leagues — mes ligues, avec le nombre de membres. */
async function listMine(req, res) {
  const result = await query(
    `SELECT l.id, l.name, l.code, sr.code AS series, l.owner_id = $1 AS is_owner,
            (SELECT COUNT(*)::int FROM league_members WHERE league_id = l.id) AS member_count
       FROM leagues l
       JOIN league_members m ON m.league_id = l.id AND m.user_id = $1
       JOIN series sr ON sr.id = l.series_id
      ORDER BY l.created_at DESC`,
    [req.user.id],
  );
  res.json(result.rows);
}

/** POST /leagues — crée une ligue { name, series } et y inscrit son créateur. */
async function create(req, res) {
  const { name, series } = req.body;

  const league = await withTransaction(async (client) => {
    // Le code doit être unique. S'il est déjà pris (très rare), on en tire un autre.
    for (let attempt = 0; attempt < MAX_CODE_ATTEMPTS; attempt += 1) {
      // "ON CONFLICT DO NOTHING" : si le code existe déjà, l'INSERT ne fait rien (sans erreur),
      // ce qui évite d'annuler la transaction.
      const inserted = await client.query(
        `INSERT INTO leagues (name, code, series_id, owner_id)
         SELECT $1, $2, id, $4 FROM series WHERE code = $3
         ON CONFLICT (code) DO NOTHING RETURNING *`,
        [name.trim(), generateCode(), series, req.user.id],
      );
      const created = inserted.rows[0];

      if (created) {
        await client.query('INSERT INTO league_members (league_id, user_id) VALUES ($1, $2)', [created.id, req.user.id]);
        return { ...created, series };
      }

      // Rien n'a été inséré : soit le code était pris, soit le championnat n'existe pas.
      const seriesCheck = await client.query('SELECT 1 FROM series WHERE code = $1', [series]);
      if (seriesCheck.rowCount === 0) {
        throw new HttpError(400, 'Championnat inconnu (f1 ou wec attendu)');
      }
    }
    throw new HttpError(503, 'Impossible de générer un code unique, réessayez');
  });

  res.status(201).json(league);
}

/** POST /leagues/join — rejoint une ligue avec son code { code }. */
async function join(req, res) {
  const code = String(req.body.code).trim().toUpperCase();

  const result = await query('SELECT * FROM leagues WHERE code = $1', [code]);
  const league = result.rows[0];
  if (!league) {
    throw new HttpError(404, 'Aucune ligue avec ce code');
  }

  // Déjà membre ? "ON CONFLICT DO NOTHING" : pas d'erreur, rien ne change.
  await query(
    'INSERT INTO league_members (league_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING',
    [league.id, req.user.id],
  );
  res.json({ id: league.id, name: league.name, code: league.code });
}

/** DELETE /leagues/:id/members/me — quitte une ligue. */
async function leave(req, res) {
  const leagueId = parseId(req.params.id);
  await query('DELETE FROM league_members WHERE league_id = $1 AND user_id = $2', [leagueId, req.user.id]);
  res.status(204).end();
}

/** GET /leagues/:id/ranking — classement des membres (somme de leurs points de pronostic). */
async function ranking(req, res) {
  const leagueId = parseId(req.params.id);
  const league = await assertMember(leagueId, req.user.id);

  // LEFT JOIN : un membre sans aucun pronostic apparaît quand même, avec 0 point.
  const result = await query(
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

  res.json({
    league: { id: league.id, name: league.name, code: league.code, series: league.series },
    ranking: assignRanks(result.rows, ['points']), // ex aequo = même rang
  });
}

module.exports = { listMine, create, join, leave, ranking, assertMember };
