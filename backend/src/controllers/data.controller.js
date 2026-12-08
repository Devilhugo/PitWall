/**
 * data.controller.js — deux routes de lecture :
 *  - GET /sync               : tout ce qui a changé depuis la dernière synchro de l'app ;
 *  - GET /standings/:series  : classements des pilotes ou des équipes.
 * Les calculs eux-mêmes sont dans services/sync.service.js et services/standings.service.js.
 */
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { getChanges } = require('../services/sync.service');
const { getStandings, STANDING_TYPES } = require('../services/standings.service');

/** GET /sync?since=2026-03-01T10:00:00Z (sans "since" : tout est renvoyé). */
async function sync(req, res) {
  const changes = await getChanges(req.query.since);
  res.json(changes);
}

/** GET /standings/f1?type=drivers&year=2026 (type = drivers ou teams, année en cours par défaut). */
async function standings(req, res) {
  const type = req.query.type || 'drivers';
  if (!STANDING_TYPES.includes(type)) {
    throw new HttpError(400, `type doit valoir : ${STANDING_TYPES.join(', ')}`);
  }

  let year = new Date().getFullYear();
  if (req.query.year) {
    year = parseId(req.query.year, 'year');
  }

  const result = await getStandings(req.params.series, year, type);
  res.json(result);
}

module.exports = { sync, standings };
