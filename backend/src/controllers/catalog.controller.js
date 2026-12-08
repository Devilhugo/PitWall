/**
 * catalog.controller.js — routes ADMIN pour gérer le "référentiel" :
 *  - équipes (teams), pilotes (drivers),
 *  - engagements (entries) = une voiture inscrite à une saison, avec son numéro et son équipage,
 *  - relance d'un import de données.
 * Indispensable pour le WEC, qui n'a pas d'API publique : on peut corriger les données à la main.
 */
const { query, withTransaction } = require('../config/db');
const HttpError = require('../utils/httpError');
const { parseId } = require('../middlewares/validate');
const { buildUpdate } = require('../utils/sql');
const catalog = require('../services/catalog.service');
const { runImport: importSeason, SERIES } = require('../services/import.service');

// Champs modifiables par PUT : "nom reçu dans le JSON" -> "colonne en base"
const TEAM_FIELDS = { name: 'name', color: 'color', nationality: 'nationality' };
const DRIVER_FIELDS = {
  firstName: 'first_name',
  lastName: 'last_name',
  code: 'code',
  nationality: 'nationality',
  birthDate: 'birth_date',
};
const ENTRY_FIELDS = { teamId: 'team_id', categoryId: 'category_id', carNumber: 'car_number', carModel: 'car_model' };

// Couleur au format #RRGGBB, ex. #FF8000
const HEX_COLOR = /^#[0-9A-Fa-f]{6}$/;

function assertColor(color) {
  if (color !== undefined && !HEX_COLOR.test(color)) {
    throw new HttpError(400, 'color doit être au format #RRGGBB');
  }
}

// ---------------------------------------------------------------------------
// Fonctions communes "modifier" et "supprimer" (identiques pour les 3 tables)
// ---------------------------------------------------------------------------

/** PUT /<table>/:id — modifie les champs autorisés envoyés. */
async function updateRow(req, res, table, fields, label) {
  const id = parseId(req.params.id);
  const result = await query(buildUpdate(table, id, req.body, fields));
  const row = result.rows[0];
  if (!row) {
    throw new HttpError(404, `${label} introuvable`);
  }
  res.json(row);
}

/** DELETE /<table>/:id */
async function deleteRow(req, res, table, label) {
  const id = parseId(req.params.id);
  const result = await query(`DELETE FROM ${table} WHERE id = $1`, [id]);
  if (result.rowCount === 0) {
    throw new HttpError(404, `${label} introuvable`);
  }
  res.status(204).end();
}

// ---------------------------------------------------------------------------
// Équipes
// ---------------------------------------------------------------------------
const teams = {
  /** POST /teams */
  async create(req, res) {
    const { series, name, color, nationality } = req.body;
    assertColor(color);

    let seriesId;
    try {
      seriesId = await catalog.seriesId({ query }, series);
    } catch {
      throw new HttpError(400, 'series doit valoir f1 ou wec');
    }

    const result = await query(
      "INSERT INTO teams (series_id, name, color, nationality) VALUES ($1, $2, COALESCE($3, '#888888'), $4) RETURNING *",
      [seriesId, name, color, nationality],
    );
    res.status(201).json(result.rows[0]);
  },

  /** PUT /teams/:id */
  async update(req, res) {
    assertColor(req.body.color);
    await updateRow(req, res, 'teams', TEAM_FIELDS, 'Équipe');
  },

  /** DELETE /teams/:id */
  async remove(req, res) {
    await deleteRow(req, res, 'teams', 'Équipe');
  },
};

// ---------------------------------------------------------------------------
// Pilotes
// ---------------------------------------------------------------------------
const drivers = {
  /** POST /drivers */
  async create(req, res) {
    const { firstName, lastName, code, nationality, birthDate } = req.body;
    const result = await query(
      'INSERT INTO drivers (first_name, last_name, code, nationality, birth_date) VALUES ($1, $2, $3, $4, $5) RETURNING *',
      [firstName, lastName, code, nationality, birthDate],
    );
    res.status(201).json(result.rows[0]);
  },

  /** PUT /drivers/:id */
  async update(req, res) {
    await updateRow(req, res, 'drivers', DRIVER_FIELDS, 'Pilote');
  },

  /** DELETE /drivers/:id */
  async remove(req, res) {
    await deleteRow(req, res, 'drivers', 'Pilote');
  },
};

// ---------------------------------------------------------------------------
// Engagements (voitures) et équipages
// ---------------------------------------------------------------------------

/**
 * Vérifie la liste des pilotes d'une voiture.
 * Format attendu : [{ driverId: 12 }, { driverId: 15, rounds: [1, 2] }]
 * (rounds = manches disputées ; absent = toute la saison)
 */
function parseCrew(crewFromBody) {
  if (!Array.isArray(crewFromBody) || crewFromBody.length === 0) {
    throw new HttpError(400, 'drivers doit être une liste non vide');
  }
  return crewFromBody.map((member) => {
    let rounds = null;
    if (member.rounds) {
      rounds = member.rounds.map((round) => parseId(round, 'rounds'));
    }
    return { driverId: parseId(member.driverId, 'driverId'), rounds };
  });
}

const entries = {
  /** POST /entries — crée la voiture ET son équipage (les deux ou rien, grâce à la transaction). */
  async create(req, res) {
    const { seasonId, teamId, categoryId, carNumber, carModel } = req.body;
    const crew = parseCrew(req.body.drivers);

    const entry = await withTransaction(async (db) => {
      const result = await db.query(
        `INSERT INTO entries (season_id, team_id, category_id, car_number, car_model)
         VALUES ($1, $2, $3, $4, $5) RETURNING *`,
        [
          parseId(seasonId, 'seasonId'),
          parseId(teamId, 'teamId'),
          categoryId === undefined ? null : categoryId,
          String(carNumber),
          carModel === undefined ? null : carModel,
        ],
      );
      const created = result.rows[0];
      await catalog.setCrew(db, created.id, crew);
      return created;
    });

    res.status(201).json(entry);
  },

  /** PUT /entries/:id */
  async update(req, res) {
    await updateRow(req, res, 'entries', ENTRY_FIELDS, 'Engagement');
  },

  /** DELETE /entries/:id */
  async remove(req, res) {
    await deleteRow(req, res, 'entries', 'Engagement');
  },

  /** PUT /entries/:id/drivers — remplace l'équipage (changement de pilote en cours de saison). */
  async setCrew(req, res) {
    const entryId = parseId(req.params.id);
    const crew = parseCrew(req.body.drivers);

    await withTransaction(async (db) => {
      const existing = await db.query('SELECT 1 FROM entries WHERE id = $1', [entryId]);
      if (existing.rowCount === 0) {
        throw new HttpError(404, 'Engagement introuvable');
      }
      await catalog.setCrew(db, entryId, crew);
    });

    res.json({ entryId, drivers: crew });
  },
};

// ---------------------------------------------------------------------------
// Import
// ---------------------------------------------------------------------------

/**
 * POST /admin/import/:series — relance l'import d'une saison.
 * F1 : depuis l'API Jolpica. WEC : depuis le fichier db/data, ou d'abord depuis fiawec.com + Wikipedia si fetch=true.
 * Corps facultatif : { "year": 2026, "fetch": true }
 */
async function runImport(req, res) {
  const { series } = req.params;
  if (!SERIES.includes(series)) {
    throw new HttpError(400, 'series doit valoir f1 ou wec');
  }

  const body = req.body || {};
  let year = new Date().getFullYear();
  if (body.year) {
    year = parseId(body.year, 'year');
  }

  try {
    const summary = await importSeason(series, year, { fetchSource: body.fetch === true, trigger: 'admin' });
    res.json(summary);
  } catch (err) {
    if (err instanceof HttpError) throw err;
    // 502 = le problème vient d'un site extérieur (source de données indisponible, format changé…)
    throw new HttpError(502, `Import impossible : ${err.message}`);
  }
}

module.exports = { teams, drivers, entries, runImport };
