/**
 * Administration du référentiel : équipes, pilotes, engagements (voiture + équipage),
 * et déclenchement des imports. Indispensable pour le WEC, qui n'a pas d'API publique.
 */
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { buildUpdate } = require('../utils/sql');
const catalog = require('../services/catalog.service');
const { runImport: importSeason, SERIES } = require('../services/import.service');

const TEAM_FIELDS = { name: 'name', color: 'color', nationality: 'nationality' };
const DRIVER_FIELDS = {
  firstName: 'first_name', lastName: 'last_name', code: 'code', nationality: 'nationality', birthDate: 'birth_date',
};
const ENTRY_FIELDS = { teamId: 'team_id', categoryId: 'category_id', carNumber: 'car_number', carModel: 'car_model' };

const HEX_COLOR = /^#[0-9A-Fa-f]{6}$/;

function assertColor(color) {
  if (color !== undefined && !HEX_COLOR.test(color)) throw new HttpError(400, 'color doit être au format #RRGGBB');
}

/** Fabrique update/remove pour une table simple (code factorisé entre équipes et pilotes). */
function simpleCrud(table, fields, label, validate = () => {}) {
  return {
    async update(req, res) {
      validate(req.body);
      const { rows: [row] } = await query(buildUpdate(table, parseId(req.params.id), req.body, fields));
      if (!row) throw new HttpError(404, `${label} introuvable`);
      res.json(row);
    },
    async remove(req, res) {
      const { rowCount } = await query(`DELETE FROM ${table} WHERE id = $1`, [parseId(req.params.id)]);
      if (!rowCount) throw new HttpError(404, `${label} introuvable`);
      res.status(204).end();
    },
  };
}

const teams = simpleCrud('teams', TEAM_FIELDS, 'Équipe', (body) => assertColor(body.color));
teams.create = async (req, res) => {
  const { series, name, color, nationality } = req.body;
  assertColor(color);
  const seriesId = await catalog.seriesId({ query }, series).catch(() => { throw new HttpError(400, 'series doit valoir f1 ou wec'); });
  const { rows: [team] } = await query(
    'INSERT INTO teams (series_id, name, color, nationality) VALUES ($1, $2, COALESCE($3, \'#888888\'), $4) RETURNING *',
    [seriesId, name, color, nationality],
  );
  res.status(201).json(team);
};

const drivers = simpleCrud('drivers', DRIVER_FIELDS, 'Pilote');
drivers.create = async (req, res) => {
  const { firstName, lastName, code, nationality, birthDate } = req.body;
  const { rows: [driver] } = await query(
    'INSERT INTO drivers (first_name, last_name, code, nationality, birth_date) VALUES ($1, $2, $3, $4, $5) RETURNING *',
    [firstName, lastName, code, nationality, birthDate],
  );
  res.status(201).json(driver);
};

/** Valide un équipage : [{ driverId, rounds? }] avec au moins un pilote. */
function parseCrew(drivers) {
  if (!Array.isArray(drivers) || drivers.length === 0) throw new HttpError(400, 'drivers doit être une liste non vide');
  return drivers.map((d) => ({
    driverId: parseId(d.driverId, 'driverId'),
    rounds: d.rounds ? d.rounds.map((r) => parseId(r, 'rounds')) : null,
  }));
}

const entries = simpleCrud('entries', ENTRY_FIELDS, 'Engagement');
entries.create = async (req, res) => {
  const { seasonId, teamId, categoryId, carNumber, carModel } = req.body;
  const crew = parseCrew(req.body.drivers);
  const entry = await withTransaction(async (db) => {
    const { rows: [created] } = await db.query(
      `INSERT INTO entries (season_id, team_id, category_id, car_number, car_model)
       VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [parseId(seasonId, 'seasonId'), parseId(teamId, 'teamId'), categoryId ?? null, String(carNumber), carModel ?? null],
    );
    await catalog.setCrew(db, created.id, crew);
    return created;
  });
  res.status(201).json(entry);
};

/** Remplace l'équipage d'une voiture (changement de pilote en cours de saison). */
entries.setCrew = async (req, res) => {
  const entryId = parseId(req.params.id);
  const crew = parseCrew(req.body.drivers);
  await withTransaction(async (db) => {
    const { rowCount } = await db.query('SELECT 1 FROM entries WHERE id = $1', [entryId]);
    if (!rowCount) throw new HttpError(404, 'Engagement introuvable');
    await catalog.setCrew(db, entryId, crew);
  });
  res.json({ entryId, drivers: crew });
};

/** Relance l'import d'une saison (F1 : API Jolpica ; WEC : fiawec.com + Wikipedia si fetch=true, sinon fichier db/data). */
async function runImport(req, res) {
  const { series } = req.params;
  if (!SERIES.includes(series)) throw new HttpError(400, 'series doit valoir f1 ou wec');
  const year = req.body?.year ? parseId(req.body.year, 'year') : new Date().getFullYear();
  try {
    res.json(await importSeason(series, year, { fetchSource: req.body?.fetch === true, trigger: 'admin' }));
  } catch (err) {
    if (err instanceof HttpError) throw err;
    throw new HttpError(502, `Import impossible : ${err.message}`);
  }
}

module.exports = { teams, drivers, entries, runImport };
