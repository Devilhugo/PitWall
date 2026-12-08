/**
 * predictions.controller.js — les pronostics.
 *
 * Un pronostic = pour UNE ligue et UNE course : le podium (1er, 2e, 3e), la pole (facultatif)
 * et, en WEC, le vainqueur de la catégorie LMGT3 (facultatif).
 * Chaque utilisateur a au plus un pronostic par ligue et par course.
 *
 * Règles vérifiées avant d'enregistrer :
 *  - l'utilisateur est membre de la ligue ;
 *  - la course appartient au même championnat que la ligue (F1 ou WEC) ;
 *  - la date limite n'est pas passée (début des qualifications) ;
 *  - les voitures choisies existent pour cette saison, sont différentes et sont dans la bonne catégorie
 *    (WEC : podium et pole en Hypercar, vainqueur de catégorie en LMGT3).
 */
const { query } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { assertMember } = require('./leagues.controller');
const { POLE_SESSIONS, PODIUM_CATEGORY, CLASS_WINNER_CATEGORY } = require('../services/scoring.service');

/**
 * Charge une course et calcule sa date limite de pronostic :
 * le début des qualifications (ou de l'Hyperpole en WEC) ; à défaut, le départ de la course.
 */
async function loadRace(raceId) {
  const result = await query(
    `SELECT r.id, r.season_id, sr.code AS series,
            COALESCE(MIN(s.start_at) FILTER (WHERE s.type = ANY ($2)), r.start_at) AS deadline
       FROM races r
       JOIN seasons se ON se.id = r.season_id
       JOIN series sr  ON sr.id = se.series_id
       LEFT JOIN sessions s ON s.race_id = r.id
      WHERE r.id = $1
      GROUP BY r.id, sr.code`,
    [raceId, POLE_SESSIONS],
  );
  const race = result.rows[0];
  if (!race) {
    throw new HttpError(404, 'Course introuvable');
  }
  return race;
}

function assertBeforeDeadline(race) {
  if (new Date() >= race.deadline) {
    throw new HttpError(409, 'Les pronostics sont fermés pour cette course', 'DEADLINE_PASSED');
  }
}

/** Lit un identifiant facultatif : absent → null, présent → nombre vérifié. */
function optionalId(value, name) {
  if (!value) return null;
  return parseId(value, name);
}

/**
 * Lit et vérifie les choix envoyés par l'app.
 * Renvoie { p1, p2, p3, pole, classWinner } (des id d'engagements, c'est-à-dire de voitures).
 */
async function parsePicks(body, race) {
  const picks = {
    p1: parseId(body.p1EntryId, 'p1EntryId'),
    p2: parseId(body.p2EntryId, 'p2EntryId'),
    p3: parseId(body.p3EntryId, 'p3EntryId'),
    pole: optionalId(body.poleEntryId, 'poleEntryId'),
    classWinner: optionalId(body.classWinnerEntryId, 'classWinnerEntryId'),
  };

  // 1. Trois voitures différentes sur le podium
  const podiumIsUnique = new Set([picks.p1, picks.p2, picks.p3]).size === 3;
  if (!podiumIsUnique) {
    throw new HttpError(400, 'Le podium doit contenir 3 voitures différentes');
  }

  // 2. Le "vainqueur de catégorie" n'existe qu'en WEC
  const winnerCategory = CLASS_WINNER_CATEGORY[race.series];
  if (picks.classWinner && !winnerCategory) {
    throw new HttpError(400, 'Pas de pronostic de catégorie pour ce championnat');
  }

  // 3. Toutes les voitures choisies existent pour la saison de la course
  const allIds = [picks.p1, picks.p2, picks.p3, picks.pole, picks.classWinner].filter(Boolean);
  const uniqueIds = [...new Set(allIds)];
  const result = await query(
    `SELECT e.id, c.code AS category FROM entries e LEFT JOIN categories c ON c.id = e.category_id
      WHERE e.id = ANY ($1) AND e.season_id = $2`,
    [uniqueIds, race.season_id],
  );
  if (result.rows.length !== uniqueIds.length) {
    throw new HttpError(400, 'Voiture inconnue pour cette saison');
  }

  // 4. Chaque voiture est dans la bonne catégorie
  const categoryOf = new Map();
  for (const row of result.rows) {
    categoryOf.set(row.id, row.category);
  }

  const podiumCategory = PODIUM_CATEGORY[race.series] ?? null; // null en F1 (pas de catégories)
  const podiumAndPole = [picks.p1, picks.p2, picks.p3, picks.pole].filter(Boolean);
  for (const entryId of podiumAndPole) {
    if (categoryOf.get(entryId) !== podiumCategory) {
      throw new HttpError(400, `Le podium et la pole se pronostiquent en ${podiumCategory}`);
    }
  }
  if (picks.classWinner && categoryOf.get(picks.classWinner) !== winnerCategory) {
    throw new HttpError(400, `La catégorie gagnante se pronostique en ${winnerCategory}`);
  }

  return picks;
}

/** Toutes les vérifications communes à la création et à la modification. */
async function validate(userId, leagueId, raceId, body) {
  const league = await assertMember(leagueId, userId);
  const race = await loadRace(raceId);
  if (league.series !== race.series) {
    throw new HttpError(400, 'Cette course n\'appartient pas au championnat de la ligue');
  }
  assertBeforeDeadline(race);
  return parsePicks(body, race);
}

/** GET /predictions?leagueId=1&raceId=2 — mes pronostics (filtres facultatifs). */
async function listMine(req, res) {
  const leagueId = optionalId(req.query.leagueId, 'leagueId');
  const raceId = optionalId(req.query.raceId, 'raceId');

  // "$2 IS NULL OR …" : si le filtre n'est pas fourni, la condition est ignorée.
  const result = await query(
    `SELECT * FROM predictions
      WHERE user_id = $1 AND ($2::int IS NULL OR league_id = $2) AND ($3::int IS NULL OR race_id = $3)
      ORDER BY created_at DESC`,
    [req.user.id, leagueId, raceId],
  );
  res.json(result.rows);
}

/**
 * POST /predictions — crée le pronostic, ou le remplace s'il existe déjà ("upsert").
 * Envoyer deux fois le même pronostic ne crée pas de doublon : c'est important pour l'app,
 * qui renvoie les pronostics saisis hors connexion dès que le réseau revient.
 * Réponse : 201 si créé, 200 si mis à jour.
 */
async function upsert(req, res) {
  const leagueId = parseId(req.body.leagueId, 'leagueId');
  const raceId = parseId(req.body.raceId, 'raceId');
  const picks = await validate(req.user.id, leagueId, raceId, req.body);

  // (xmax = 0) est une astuce PostgreSQL : vrai si la ligne vient d'être insérée, faux si elle a été mise à jour.
  const result = await query(
    `INSERT INTO predictions (user_id, league_id, race_id, p1_entry_id, p2_entry_id, p3_entry_id, pole_entry_id, class_winner_entry_id)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
     ON CONFLICT (user_id, league_id, race_id) DO UPDATE SET
       p1_entry_id = EXCLUDED.p1_entry_id, p2_entry_id = EXCLUDED.p2_entry_id, p3_entry_id = EXCLUDED.p3_entry_id,
       pole_entry_id = EXCLUDED.pole_entry_id, class_winner_entry_id = EXCLUDED.class_winner_entry_id, updated_at = now()
     RETURNING *, (xmax = 0) AS created`,
    [req.user.id, leagueId, raceId, picks.p1, picks.p2, picks.p3, picks.pole, picks.classWinner],
  );

  const prediction = { ...result.rows[0] };
  const wasCreated = prediction.created;
  delete prediction.created; // champ technique, inutile pour le client
  res.status(wasCreated ? 201 : 200).json(prediction);
}

/** Charge un de MES pronostics (404 s'il n'existe pas ou appartient à quelqu'un d'autre). */
async function loadOwn(id, userId) {
  const result = await query('SELECT * FROM predictions WHERE id = $1 AND user_id = $2', [id, userId]);
  const prediction = result.rows[0];
  if (!prediction) {
    throw new HttpError(404, 'Pronostic introuvable');
  }
  return prediction;
}

/** PUT /predictions/:id — modifie un pronostic existant. */
async function update(req, res) {
  const current = await loadOwn(parseId(req.params.id), req.user.id);
  const picks = await validate(req.user.id, current.league_id, current.race_id, req.body);

  const result = await query(
    `UPDATE predictions SET p1_entry_id = $2, p2_entry_id = $3, p3_entry_id = $4, pole_entry_id = $5,
            class_winner_entry_id = $6, updated_at = now()
      WHERE id = $1 RETURNING *`,
    [current.id, picks.p1, picks.p2, picks.p3, picks.pole, picks.classWinner],
  );
  res.json(result.rows[0]);
}

/** DELETE /predictions/:id — supprime un pronostic (seulement avant la date limite). */
async function remove(req, res) {
  const current = await loadOwn(parseId(req.params.id), req.user.id);
  const race = await loadRace(current.race_id);
  assertBeforeDeadline(race);

  await query('DELETE FROM predictions WHERE id = $1', [current.id]);
  res.status(204).end();
}

module.exports = { listMine, upsert, update, remove };
