/**
 * Actualisation automatique des données réelles, côté serveur : le calendrier et les résultats
 * suivent la vraie vie sans intervention, et l'app récupère les nouveautés à sa prochaine synchro.
 *
 * Toutes les 30 minutes, pour chaque championnat, on réimporte :
 *  - si une course est terminée depuis peu et n'a pas encore de résultats (les sources publient
 *    quelques heures après l'arrivée : on réessaie au plus toutes les 2 heures, pendant 3 jours) ;
 *  - ou si le dernier import réussi date de plus de 24 h (horaires modifiés, course reportée…).
 * L'historique est en base (import_runs) : redémarrer le serveur ne relance pas tout.
 * C'est le serveur qui travaille, pas le téléphone : aucun impact sur la batterie.
 */
const { query } = require('../config/db');
const { runImport, SERIES } = require('./import.service');

const CHECK_EVERY_MS = 30 * 60 * 1000;
const FIRST_CHECK_MS = 15 * 1000;

// Durée estimée d'une course, pour savoir quand elle est terminée.
const RACE_DURATION_SQL = `CASE WHEN sr.code = 'f1' THEN interval '3 hours'
                                WHEN ra.name ILIKE '%24 Hours%' THEN interval '25 hours'
                                ELSE interval '7 hours' END`;

/** Saisons dont une course vient de se terminer sans résultats, ou dont l'import date de plus de 24 h. */
async function seasonsToRefresh(series) {
  const { rows } = await query(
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
  const hoursAgo = (date) => (date ? (Date.now() - new Date(date).getTime()) / 3_600_000 : Infinity);
  return rows.filter((r) => (r.awaiting_results && hoursAgo(r.last_attempt) >= 2) || hoursAgo(r.last_success) >= 24)
    .map((r) => ({ year: r.year, reason: r.awaiting_results ? 'résultats attendus' : 'mise à jour quotidienne' }));
}

async function tick() {
  for (const series of SERIES) {
    try {
      for (const { year, reason } of await seasonsToRefresh(series)) {
        const summary = await runImport(series, year, { fetchSource: true, trigger: 'auto' });
        console.log(`↻ ${series.toUpperCase()} ${year} actualisé (${reason}) : ${summary.results} résultats, ${summary.predictionsScored} pronostics recalculés`);
      }
    } catch (err) {
      console.warn(`↻ ${series.toUpperCase()} : actualisation impossible (${err.message})`);
    }
  }
}

/** Démarre la boucle (désactivable avec AUTO_REFRESH=false). Les timers ne bloquent pas l'arrêt du process. */
function startAutoRefresh() {
  if (process.env.AUTO_REFRESH === 'false') return;
  setTimeout(tick, FIRST_CHECK_MS).unref();
  setInterval(tick, CHECK_EVERY_MS).unref();
}

module.exports = { startAutoRefresh, seasonsToRefresh };
