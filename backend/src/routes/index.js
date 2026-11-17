/**
 * Déclaration de toutes les routes de l'API (préfixe /api).
 * La documentation détaillée de chaque route est dans docs/openapi.yaml (Swagger : /api-docs).
 */
const { Router } = require('express');
const rateLimit = require('express-rate-limit');
const wrap = require('../utils/asyncHandler');
const { requireAuth, requireAdmin } = require('../middlewares/auth');
const { requireBody } = require('../middlewares/validate');
const auth = require('../controllers/auth.controller');
const races = require('../controllers/races.controller');
const leagues = require('../controllers/leagues.controller');
const predictions = require('../controllers/predictions.controller');
const data = require('../controllers/data.controller');
const catalog = require('../controllers/catalog.controller');

const router = Router();
const admin = [requireAuth, requireAdmin];

// Limite les tentatives de connexion (protection contre le brute force).
const authLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 30, standardHeaders: 'draft-7', legacyHeaders: false });

// --- Authentification ---
router.post('/auth/register', authLimiter, requireBody('email', 'username', 'password'), wrap(auth.register));
router.post('/auth/login', authLimiter, requireBody('email', 'password'), wrap(auth.login));
router.post('/auth/refresh', authLimiter, requireBody('refreshToken'), wrap(auth.refresh));
router.post('/auth/logout', requireBody('refreshToken'), wrap(auth.logout));
router.get('/auth/me', requireAuth, wrap(auth.me));

// --- Données publiques ---
router.get('/sync', wrap(data.sync));
router.get('/standings/:series', wrap(data.standings));
router.get('/races', wrap(races.list));
router.get('/races/:id/results', wrap(races.results));

// --- Administration (saisie des courses et résultats, notamment WEC) ---
router.post('/races', ...admin, requireBody('seasonId', 'round', 'name', 'startAt'), wrap(races.create));
router.put('/races/:id', ...admin, wrap(races.update));
router.delete('/races/:id', ...admin, wrap(races.remove));
router.put('/sessions/:id/results', ...admin, requireBody('results'), wrap(races.setSessionResults));
router.post('/teams', ...admin, requireBody('series', 'name'), wrap(catalog.teams.create));
router.put('/teams/:id', ...admin, wrap(catalog.teams.update));
router.delete('/teams/:id', ...admin, wrap(catalog.teams.remove));
router.post('/drivers', ...admin, requireBody('firstName', 'lastName'), wrap(catalog.drivers.create));
router.put('/drivers/:id', ...admin, wrap(catalog.drivers.update));
router.delete('/drivers/:id', ...admin, wrap(catalog.drivers.remove));
router.post('/entries', ...admin, requireBody('seasonId', 'teamId', 'carNumber', 'drivers'), wrap(catalog.entries.create));
router.put('/entries/:id', ...admin, wrap(catalog.entries.update));
router.put('/entries/:id/drivers', ...admin, requireBody('drivers'), wrap(catalog.entries.setCrew));
router.delete('/entries/:id', ...admin, wrap(catalog.entries.remove));
router.post('/admin/import/:series', ...admin, wrap(catalog.runImport));

// --- Ligues ---
router.get('/leagues', requireAuth, wrap(leagues.listMine));
router.post('/leagues', requireAuth, requireBody('name', 'series'), wrap(leagues.create));
router.post('/leagues/join', requireAuth, requireBody('code'), wrap(leagues.join));
router.delete('/leagues/:id/members/me', requireAuth, wrap(leagues.leave));
router.get('/leagues/:id/ranking', requireAuth, wrap(leagues.ranking));

// --- Pronostics ---
router.get('/predictions', requireAuth, wrap(predictions.listMine));
router.post('/predictions', requireAuth, requireBody('leagueId', 'raceId', 'p1EntryId', 'p2EntryId', 'p3EntryId'), wrap(predictions.upsert));
router.put('/predictions/:id', requireAuth, requireBody('p1EntryId', 'p2EntryId', 'p3EntryId'), wrap(predictions.update));
router.delete('/predictions/:id', requireAuth, wrap(predictions.remove));

module.exports = router;
