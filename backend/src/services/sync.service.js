/**
 * sync.service.js — synchronisation du cache de l'app mobile (appelée à l'écran de démarrage).
 *
 * Idée : l'app garde une copie des données sur le téléphone (pour fonctionner hors connexion).
 * Plutôt que de tout retélécharger à chaque fois, elle demande "ce qui a changé depuis telle date".
 *
 * Déroulement :
 *  1. On note l'heure du serveur AVANT de lire les données (serverTime).
 *  2. On renvoie toutes les lignes modifiées après `since` (colonne updated_at),
 *     ainsi que la liste des lignes supprimées depuis `since` (table `deletions`).
 *  3. L'app enregistre ces changements, puis garde serverTime : ce sera son `since` la prochaine fois.
 * Une ligne modifiée pendant la lecture sera renvoyée la fois suivante : rien n'est jamais perdu.
 *
 * Cas particulier : si la base a été réinitialisée depuis la dernière synchro de l'app
 * (since < date de la table sync_epoch), on ne sait plus ce qui a été supprimé.
 * On renvoie alors tout avec reset = true, et l'app vide son cache avant de tout recharger.
 */
const { query } = require('../config/db');
const HttpError = require('../utils/httpError');

// Une requête par table envoyée à l'app. $1 = la date `since`.
// series et seasons sont minuscules : on les renvoie toujours en entier.
const SYNC_QUERIES = {
  series: 'SELECT id, code, name FROM series',
  seasons: 'SELECT id, series_id, year FROM seasons',
  categories: 'SELECT * FROM categories WHERE updated_at > $1',
  teams: 'SELECT * FROM teams WHERE updated_at > $1',
  drivers: 'SELECT * FROM drivers WHERE updated_at > $1',
  // Pour chaque voiture : la liste des id de ses pilotes (driver_ids) et le détail de l'équipage (crew).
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

/** Lit le paramètre `since` (date ISO). Absent → 1er janvier 1970, c'est-à-dire "tout". */
function parseSince(value) {
  if (!value) {
    return new Date(0);
  }
  const since = new Date(value);
  if (Number.isNaN(since.getTime())) {
    throw new HttpError(400, 'Paramètre since invalide (ISO 8601 attendu)');
  }
  return since;
}

/**
 * Renvoie :
 * {
 *   serverTime : heure du serveur, à renvoyer comme `since` la prochaine fois,
 *   full       : true si tout est renvoyé (première synchro ou reset),
 *   reset      : true si l'app doit vider son cache avant d'appliquer,
 *   data       : { races: [...], teams: [...], ... }  lignes nouvelles ou modifiées,
 *   deleted    : { races: [3, 8], ... }              id des lignes supprimées
 * }
 */
async function getChanges(sinceParam) {
  const requested = parseSince(sinceParam);

  const clock = await query('SELECT now(), (SELECT max(created_at) FROM sync_epoch) AS epoch');
  const serverTime = clock.rows[0].now;
  const epoch = clock.rows[0].epoch; // date de la dernière réinitialisation de la base

  const reset = Boolean(sinceParam) && requested < epoch;
  const since = reset ? new Date(0) : requested;

  // Les requêtes ne dépendent pas les unes des autres : on les lance toutes en même temps.
  const tableNames = Object.keys(SYNC_QUERIES);
  const tableResults = await Promise.all(tableNames.map((name) => {
    const sql = SYNC_QUERIES[name];
    const params = sql.includes('$1') ? [since] : [];
    return query(sql, params);
  }));
  const data = {};
  tableNames.forEach((name, i) => {
    data[name] = tableResults[i].rows;
  });

  // Suppressions : { nom de table: [id, id, …] }
  const deletionsQuery = await query('SELECT table_name, record_id FROM deletions WHERE deleted_at > $1', [since]);
  const deleted = {};
  for (const row of deletionsQuery.rows) {
    if (!deleted[row.table_name]) {
      deleted[row.table_name] = [];
    }
    deleted[row.table_name].push(row.record_id);
  }

  return { serverTime, full: !sinceParam || reset, reset, data, deleted };
}

module.exports = { getChanges };
