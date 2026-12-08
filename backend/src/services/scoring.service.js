/**
 * scoring.service.js — calcul des points des pronostics.
 *
 * Barème (c'est le SEUL endroit où il est défini) :
 *  - voiture à la bonne place du podium           : 10 pts
 *  - voiture sur le podium mais à une autre place :  3 pts
 *  - pole position exacte                         :  5 pts
 *  - WEC uniquement : vainqueur LMGT3 exact       :  5 pts
 * Score maximum : 35 pts en F1 (3×10 + 5), 40 pts en WEC (35 + 5).
 *
 * En WEC, plusieurs catégories courent ensemble. Le podium et la pole se jugent dans la
 * catégorie reine (Hypercar), avec la position DANS cette catégorie.
 *
 * Exemple : podium réel [A, B, C], pronostic [A, C, D]
 *   A bien placé → 10, C sur le podium mais mal placé → 3, D absent → 0. Total : 13.
 */
const SCORING = { exactPosition: 10, podiumWrongPosition: 3, pole: 5, classWinner: 5 };

// Sessions qui donnent la pole, par ordre de priorité : l'Hyperpole (WEC) passe avant les qualifications.
const POLE_SESSIONS = ['HYPERPOLE', 'QUALIFYING'];

// Catégorie du podium et de la pole pour chaque championnat (null = pas de catégorie, cas de la F1).
const PODIUM_CATEGORY = { f1: null, wec: 'HYPERCAR' };

// Catégorie du bonus "vainqueur de catégorie" (null = pas de bonus).
const CLASS_WINNER_CATEGORY = { f1: null, wec: 'LMGT3' };

/**
 * Calcule le score d'un pronostic. Fonction "pure" : pas d'accès à la base, donc facile à tester.
 *
 * @param {{p1:number, p2:number, p3:number, pole:number|null, classWinner:number|null}} prediction
 *        les voitures choisies (id d'engagement)
 * @param {{podium:number[], pole:number|null, classWinner:number|null}} outcome
 *        le résultat réel (voir raceOutcome)
 * @returns {number} nombre de points
 */
function computeScore(prediction, outcome) {
  let score = 0;

  // Podium
  const predictedPodium = [prediction.p1, prediction.p2, prediction.p3];
  for (let place = 0; place < 3; place += 1) {
    const entryId = predictedPodium[place];
    if (outcome.podium[place] === entryId) {
      score += SCORING.exactPosition;
    } else if (outcome.podium.includes(entryId)) {
      score += SCORING.podiumWrongPosition;
    }
  }

  // Pole position
  if (outcome.pole !== null && prediction.pole === outcome.pole) {
    score += SCORING.pole;
  }

  // Vainqueur de catégorie (WEC)
  if (outcome.classWinner !== null && prediction.classWinner === outcome.classWinner) {
    score += SCORING.classWinner;
  }

  return score;
}

/**
 * À partir des résultats d'une course, trouve le podium, la pole et le vainqueur de catégorie.
 * Fonction pure, elle aussi.
 *
 * @param {{type:string, entry_id:number, rank:number|null, category:string|null}[]} rows
 *        résultats des sessions RACE / QUALIFYING / HYPERPOLE (rank = position dans la catégorie)
 * @param {'f1'|'wec'} series
 * @returns {{podium:number[], pole:number|null, classWinner:number|null}}
 */
function raceOutcome(rows, series) {
  const podiumCategory = PODIUM_CATEGORY[series] ?? null;
  const winnerCategory = CLASS_WINNER_CATEGORY[series] ?? null;

  // Voitures classées en course
  const raceRows = rows.filter((r) => r.type === 'RACE' && r.rank !== null);

  // Podium : les 3 premiers de la bonne catégorie, du 1er au 3e
  const podiumRows = raceRows.filter((r) => r.category === podiumCategory && r.rank <= 3);
  podiumRows.sort((a, b) => a.rank - b.rank);
  const podium = podiumRows.map((r) => r.entry_id);

  // Pole : le 1er de l'Hyperpole s'il existe, sinon le 1er des qualifications
  let pole = null;
  for (const sessionType of POLE_SESSIONS) {
    const first = rows.find((r) => r.type === sessionType && r.category === podiumCategory && r.rank === 1);
    if (first) {
      pole = first.entry_id;
      break;
    }
  }

  // Vainqueur de la catégorie bonus (WEC seulement)
  let classWinner = null;
  if (winnerCategory) {
    const winner = raceRows.find((r) => r.category === winnerCategory && r.rank === 1);
    if (winner) {
      classWinner = winner.entry_id;
    }
  }

  return { podium, pole, classWinner };
}

/**
 * Recalcule le score de TOUS les pronostics d'une course et l'enregistre en base.
 * Appelé après chaque saisie ou import de résultats.
 * Tant que le podium n'est pas complet (course pas encore courue), rien n'est calculé.
 *
 * @param {number} raceId
 * @param {object} db connexion (souvent le client d'une transaction)
 * @returns {Promise<number>} nombre de pronostics mis à jour
 */
async function recomputeRaceScores(raceId, db) {
  // rank = position au général en F1 (pas de catégorie), position dans la catégorie en WEC.
  const resultsQuery = await db.query(
    `SELECT s.type, r.entry_id, c.code AS category, sr.code AS series,
            CASE WHEN c.id IS NULL THEN r.position ELSE r.class_position END AS rank
       FROM results r
       JOIN sessions s  ON s.id = r.session_id
       JOIN races ra    ON ra.id = s.race_id
       JOIN seasons se  ON se.id = ra.season_id
       JOIN series sr   ON sr.id = se.series_id
       JOIN entries e   ON e.id = r.entry_id
       LEFT JOIN categories c ON c.id = e.category_id
      WHERE s.race_id = $1 AND (s.type = 'RACE' OR s.type = ANY ($2))`,
    [raceId, POLE_SESSIONS],
  );
  const rows = resultsQuery.rows;
  if (rows.length === 0) return 0;

  const outcome = raceOutcome(rows, rows[0].series);
  if (outcome.podium.length < 3) return 0;

  const predictionsQuery = await db.query('SELECT * FROM predictions WHERE race_id = $1', [raceId]);
  const predictions = predictionsQuery.rows;
  if (predictions.length === 0) return 0;

  const ids = [];
  const scores = [];
  for (const p of predictions) {
    ids.push(p.id);
    scores.push(computeScore({
      p1: p.p1_entry_id,
      p2: p.p2_entry_id,
      p3: p.p3_entry_id,
      pole: p.pole_entry_id,
      classWinner: p.class_winner_entry_id,
    }, outcome));
  }

  // Une seule requête pour tout mettre à jour : unnest associe ids[i] avec scores[i].
  await db.query(
    'UPDATE predictions p SET score = u.score FROM unnest($1::int[], $2::int[]) AS u(id, score) WHERE p.id = u.id',
    [ids, scores],
  );
  return predictions.length;
}

module.exports = {
  SCORING, POLE_SESSIONS, PODIUM_CATEGORY, CLASS_WINNER_CATEGORY, computeScore, raceOutcome, recomputeRaceScores,
};
