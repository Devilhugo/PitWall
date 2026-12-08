/**
 * auto-refresh.service.js — met à jour les données réelles automatiquement, sans intervention.
 *
 * Toutes les 30 minutes, pour chaque championnat, on réimporte la saison si :
 *  - une course vient de se terminer et n'a pas encore de résultats
 *    (les sources publient quelques heures après l'arrivée : on réessaie au plus toutes les 2 h, pendant 3 jours) ;
 *  - OU le dernier import réussi date de plus de 24 h (horaire modifié, course reportée…).
 *
 * L'historique des imports est en base (table import_runs) : redémarrer le serveur ne relance pas tout.
 * C'est le serveur qui fait ce travail, pas le téléphone : aucun impact sur sa batterie.
 */
const { query } = require('../config/db');
const { runImport, SERIES } = require('./import.service');

const CHECK_EVERY_MS = 30 * 60 * 1000; // 30 minutes
const FIRST_CHECK_MS = 15 * 1000; // première vérification 15 s après le démarrage
const RETRY_AFTER_HOURS = 2; // délai minimum entre deux essais quand on attend des résultats
const DAILY_REFRESH_HOURS = 24; // mise à jour quotidienne

// Durée estimée d'une course (en SQL), pour savoir quand elle est terminée :
// 3 h en F1, 25 h pour les 24 Heures, 7 h pour les autres courses WEC.
const RACE_DURATION_SQL = `CASE WHEN sr.code = 'f1' THEN interval '3 hours'
                                WHEN ra.name ILIKE '%24 Hours%' THEN interval '25 hours'
                                ELSE interval '7 hours' END`;

/** Nombre d'heures écoulées depuis `date` (l'infini si la date est absente). */
function hoursSince(date) {
  if (!date) return Infinity;
  return (Date.now() - new Date(date).getTime()) / 3_600_000;
}

/**
 * Renvoie les saisons d'un championnat à réimporter maintenant, avec la raison.
 * Exemple : [{ year: 2026, reason: 'résultats attendus' }]
 */
async function seasonsToRefresh(series) {
  // Pour chaque saison en cours ou future :
  //  - awaiting_results : une course est finie depuis moins de 3 jours et n'a aucun résultat ;
  //  - last_success     : date du dernier import réussi ;
  //  - last_attempt     : date de la dernière tentative (réussie ou non).
  const result = await query(
    `WITH last_run AS (
       SELECT year, max(created_at) FILTER (WHERE error IS NULL) AS success, max(created_at) AS attempt
         FROM import_runs WHERE series = $1 GROUP BY year
     )
     SELECT se.year,
            bool_or(s.start_at + ${RACE_DURATION_SQL} < now()
                    AND s.start_at > now() - interval '3 days'
                    AND NOT EXISTS (SELECT 1 FROM results r WHERE r.session_id = s.id)) AS awaiting_results,
            max(lr.success) AS last_success, max(lr.attempt) AS last_attempt
       FROM races ra
       JOIN seasons se ON se.id = ra.season_id
       JOIN series sr  ON sr.id = se.series_id AND sr.code = $1
       JOIN sessions s ON s.race_id = ra.id AND s.type = 'RACE'
       LEFT JOIN last_run lr ON lr.year = se.year
      WHERE se.year >= extract(year FROM now())::int
      GROUP BY se.year`,
    [series],
  );

  const toRefresh = [];
  for (const season of result.rows) {
    const waitingAndCanRetry = season.awaiting_results && hoursSince(season.last_attempt) >= RETRY_AFTER_HOURS;
    const dailyUpdateDue = hoursSince(season.last_success) >= DAILY_REFRESH_HOURS;
    if (waitingAndCanRetry || dailyUpdateDue) {
      toRefresh.push({
        year: season.year,
        reason: season.awaiting_results ? 'résultats attendus' : 'mise à jour quotidienne',
      });
    }
  }
  return toRefresh;
}

/** Une vérification : réimporte ce qui doit l'être, championnat par championnat. */
async function tick() {
  for (const series of SERIES) {
    try {
      const seasons = await seasonsToRefresh(series);
      for (const { year, reason } of seasons) {
        const summary = await runImport(series, year, { fetchSource: true, trigger: 'auto' });
        console.log(`↻ ${series.toUpperCase()} ${year} actualisé (${reason}) : ${summary.results} résultats, ${summary.predictionsScored} pronostics recalculés`);
      }
    } catch (err) {
      // Une source indisponible ne doit pas arrêter le serveur : on réessaiera au prochain passage.
      console.warn(`↻ ${series.toUpperCase()} : actualisation impossible (${err.message})`);
    }
  }
}

/**
 * Démarre les vérifications périodiques (désactivable avec AUTO_REFRESH=false dans .env).
 * .unref() : ces minuteries n'empêchent pas le programme de s'arrêter.
 */
function startAutoRefresh() {
  if (process.env.AUTO_REFRESH === 'false') return;
  setTimeout(tick, FIRST_CHECK_MS).unref();
  setInterval(tick, CHECK_EVERY_MS).unref();
}

module.exports = { startAutoRefresh, seasonsToRefresh };
