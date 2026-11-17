/**
 * Endpoints de lecture "agrégée" : synchronisation du cache et classements.
 */
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { getChanges } = require('../services/sync.service');
const { getStandings, STANDING_TYPES } = require('../services/standings.service');

async function sync(req, res) {
  res.json(await getChanges(req.query.since));
}

async function standings(req, res) {
  const type = req.query.type || 'drivers';
  if (!STANDING_TYPES.includes(type)) throw new HttpError(400, `type doit valoir : ${STANDING_TYPES.join(', ')}`);
  const year = req.query.year ? parseId(req.query.year, 'year') : new Date().getFullYear();
  res.json(await getStandings(req.params.series, year, type));
}

module.exports = { sync, standings };
