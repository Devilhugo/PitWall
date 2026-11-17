/**
 * Calcul des points de pronostic.
 *
 * Barème (modifiable ici uniquement) :
 *  - pilote/voiture à la bonne place du podium : 10 pts
 *  - sur le podium mais à une autre place      :  3 pts
 *  - pole position exacte                       :  5 pts
 *  - WEC : vainqueur LMGT3 exact                :  5 pts ("catégorie gagnante")
 * Score maximum : 35 pts en F1, 40 pts en WEC.
 *
 * En WEC, le podium et la pole se jugent dans la catégorie reine (Hypercar), sur la position
 * DANS la catégorie : c'est ce qui intéresse les fans, et c'est l'information officielle publiée.
 */
const SCORING = { exactPosition: 10, podiumWrongPosition: 3, pole: 5, classWinner: 5 };
// Ordre de préférence pour la pole : l'Hyperpole (WEC) prime sur les qualifications.
const POLE_SESSIONS = ['HYPERPOLE', 'QUALIFYING'];
// Catégorie du podium et de la pole (null = pas de catégorie, F1), et catégorie du bonus.
const PODIUM_CATEGORY = { f1: null, wec: 'HYPERCAR' };
const CLASS_WINNER_CATEGORY = { f1: null, wec: 'LMGT3' };

/**
 * Fonction pure (sans accès base) : facile à tester et à décrire dans le rapport.
 * @param {{p1:number,p2:number,p3:number,pole:number|null,classWinner:number|null}} prediction
 * @param {{podium:number[], pole:number|null, classWinner:number|null}} outcome engagements réellement classés
 */
function computeScore(prediction, outcome) {
  const { podium, pole, classWinner } = outcome;
  const predicted = [prediction.p1, prediction.p2, prediction.p3];
  let score = predicted.reduce((total, entryId, index) => {
    if (podium[index] === entryId) return total + SCORING.exactPosition;
    if (podium.includes(entryId)) return total + SCORING.podiumWrongPosition;
    return total;
  }, 0);
  if (pole !== null && prediction.pole === pole) score += SCORING.pole;
  if (classWinner !== null && prediction.classWinner === classWinner) score += SCORING.classWinner;
  return score;
}

/**
 * Extrait le résultat utile au barème à partir des lignes de résultats d'une course.
 * Fonction pure, elle aussi testable sans base.
 * @param {{type:string, entry_id:number, rank:number|null, category:string|null}[]} rows
 */
function raceOutcome(rows, series) {
  const podiumCategory = PODIUM_CATEGORY[series] ?? null;
  const winnerCategory = CLASS_WINNER_CATEGORY[series] ?? null;
  const race = rows.filter((r) => r.type === 'RACE' && r.rank !== null);

  const podium = race.filter((r) => r.category === podiumCategory && r.rank <= 3)
    .sort((a, b) => a.rank - b.rank).map((r) => r.entry_id);
  const pole = POLE_SESSIONS
    .map((type) => rows.find((r) => r.type === type && r.category === podiumCategory && r.rank === 1))
    .find(Boolean)?.entry_id ?? null;
  const classWinner = winnerCategory
    ? race.find((r) => r.category === winnerCategory && r.rank === 1)?.entry_id ?? null
    : null;
  return { podium, pole, classWinner };
}

/**
 * Recalcule le score de tous les pronostics d'une course.
 * Appelé après la saisie ou l'import des résultats ; sans podium complet, rien n'est calculé.
 * @returns {Promise<number>} nombre de pronostics mis à jour
 */
async function recomputeRaceScores(raceId, db) {
  const { rows } = await db.query(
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
  if (rows.length === 0) return 0;

  const outcome = raceOutcome(rows, rows[0].series);
  if (outcome.podium.length < 3) return 0;

  const { rows: predictions } = await db.query('SELECT * FROM predictions WHERE race_id = $1', [raceId]);
  if (predictions.length === 0) return 0;

  const ids = predictions.map((p) => p.id);
  const scores = predictions.map((p) => computeScore({
    p1: p.p1_entry_id, p2: p.p2_entry_id, p3: p.p3_entry_id, pole: p.pole_entry_id, classWinner: p.class_winner_entry_id,
  }, outcome));
  // Une seule requête pour toutes les mises à jour (au lieu d'un UPDATE par pronostic).
  await db.query(
    'UPDATE predictions p SET score = u.score FROM unnest($1::int[], $2::int[]) AS u(id, score) WHERE p.id = u.id',
    [ids, scores],
  );
  return predictions.length;
}

module.exports = {
  SCORING, POLE_SESSIONS, PODIUM_CATEGORY, CLASS_WINNER_CATEGORY, computeScore, raceOutcome, recomputeRaceScores,
};
