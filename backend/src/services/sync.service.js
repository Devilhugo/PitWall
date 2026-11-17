/**
 * Synchronisation incrémentale pour le cache mobile (appelée au Splash Screen).
 *
 * Algorithme :
 *  1. On relève l'heure du serveur AVANT de lire les données (serverTime).
 *  2. On renvoie chaque ligne dont updated_at > since, ainsi que les suppressions
 *     (table `deletions`) survenues depuis since.
 *  3. Le mobile applique les changements (upsert idempotent) puis mémorise serverTime,
 *     qui servira de `since` à la prochaine synchro.
 * Une ligne modifiée pendant la lecture sera simplement renvoyée la fois suivante :
 * aucun changement n'est perdu, au pire il est reçu deux fois (sans effet grâce à l'upsert).
 *
 * Si la base a été réinitialisée après la dernière synchro du mobile (since < sync_epoch),
 * l'historique des suppressions est perdu : on renvoie tout avec reset = true, et le mobile
 * vide son cache avant d'appliquer les données.
 */
const { query } = require('../config/db');
const HttpError = require('../utils/httpError');
const { groupBy } = require('../utils/ranking');

// Tables de référence très petites : renvoyées en entier à chaque synchro.
// Les autres sont filtrées sur updated_at ($1).
const SYNC_QUERIES = {
  series: 'SELECT id, code, name FROM series',
  seasons: 'SELECT id, series_id, year FROM seasons',
  categories: 'SELECT * FROM categories WHERE updated_at > $1',
  teams: 'SELECT * FROM teams WHERE updated_at > $1',
  drivers: 'SELECT * FROM drivers WHERE updated_at > $1',
  entries: `SELECT e.*, COALESCE(array_agg(ed.driver_id) FILTER (WHERE ed.driver_id IS NOT NULL), '{}') AS driver_ids,
                   COALESCE(json_agg(json_build_object('driver_id', ed.driver_id, 'rounds', ed.rounds))
                            FILTER (WHERE ed.driver_id IS NOT NULL), '[]') AS crew
              FROM entries e LEFT JOIN entry_drivers ed ON ed.entry_id = e.id
             WHERE e.updated_at > $1 GROUP BY e.id`,
  races: 'SELECT * FROM races WHERE updated_at > $1',
  sessions: 'SELECT * FROM sessions WHERE updated_at > $1',
  results: `SELECT id, session_id, entry_id, team_id, position, class_position, points::float AS points, status, updated_at
              FROM results WHERE updated_at > $1`,
};

function parseSince(value) {
  if (!value) return new Date(0);
  const since = new Date(value);
  if (Number.isNaN(since.getTime())) throw new HttpError(400, 'Paramètre since invalide (ISO 8601 attendu)');
  return since;
}

async function getChanges(sinceParam) {
  const requested = parseSince(sinceParam);
  const { rows: [{ now: serverTime, epoch }] } = await query('SELECT now(), (SELECT max(created_at) FROM sync_epoch) AS epoch');
  const reset = Boolean(sinceParam) && requested < epoch;
  const since = reset ? new Date(0) : requested;

  // Les requêtes sont indépendantes : elles s'exécutent en parallèle sur le pool.
  const tables = await Promise.all(
    Object.entries(SYNC_QUERIES).map(async ([name, sql]) => {
      const { rows } = await query(sql, sql.includes('$1') ? [since] : []);
      return [name, rows];
    }),
  );

  const { rows: deletions } = await query(
    'SELECT table_name, record_id FROM deletions WHERE deleted_at > $1', [since],
  );
  const deleted = Object.fromEntries(
    [...groupBy(deletions, (d) => d.table_name)].map(([table, rows]) => [table, rows.map((r) => r.record_id)]),
  );

  return { serverTime, full: !sinceParam || reset, reset, data: Object.fromEntries(tables), deleted };
}

module.exports = { getChanges };
