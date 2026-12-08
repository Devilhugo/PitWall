/**
 * routes/index.js — la liste de TOUTES les adresses de l'API (toutes préfixées par /api).
 *
 * Chaque ligne se lit ainsi :
 *     router.<méthode HTTP>('<chemin>', <vérifications…>, <contrôleur>)
 * Exemple :
 *     router.post('/leagues', requireAuth, requireBody('name', 'series'), wrap(leagues.create));
 *     → POST /api/leagues : il faut être connecté, envoyer "name" et "series", puis leagues.create s'exécute.
 *
 * Les vérifications possibles :
 *  - requireAuth            : l'utilisateur doit être connecté (jeton valide) ;
 *  - ...admin               : il doit en plus être administrateur ;
 *  - requireBody('a', 'b')  : les champs a et b doivent être présents dans le corps JSON ;
 *  - authLimiter            : limite le nombre d'essais (contre les attaques par force brute).
 * `wrap(...)` permet aux contrôleurs async de remonter leurs erreurs (voir utils/asyncHandler.js).
 *
 * Le détail de chaque route (paramètres, réponses) est documenté dans docs/openapi.yaml (page /api-docs).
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

// Raccourci : "connecté ET administrateur"
const admin = [requireAuth, requireAdmin];

// Au maximum 30 tentatives par tranche de 15 minutes et par adresse IP.
const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 30,
  standardHeaders: 'draft-7',
  legacyHeaders: false,
});

// ---------------------------------------------------------------------------
// Authentification (inscription, connexion, renouvellement du jeton, déconnexion)
// ---------------------------------------------------------------------------
router.post('/auth/register', authLimiter, requireBody('email', 'username', 'password'), wrap(auth.register));
router.post('/auth/login', authLimiter, requireBody('email', 'password'), wrap(auth.login));
router.post('/auth/refresh', authLimiter, requireBody('refreshToken'), wrap(auth.refresh));
router.post('/auth/logout', requireBody('refreshToken'), wrap(auth.logout));
router.get('/auth/me', requireAuth, wrap(auth.me));

// ---------------------------------------------------------------------------
// Données publiques (pas besoin d'être connecté)
// ---------------------------------------------------------------------------
router.get('/sync', wrap(data.sync)); // tout ce qui a changé depuis une date (cache du mobile)
router.get('/standings/:series', wrap(data.standings)); // classements F1 ou WEC
router.get('/races', wrap(races.list)); // calendrier
router.get('/races/:id/results', wrap(races.results)); // résultats d'une course

// ---------------------------------------------------------------------------
// Administration : saisie des courses, résultats, équipes, pilotes, voitures (surtout pour le WEC)
// ---------------------------------------------------------------------------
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

router.post('/admin/import/:series', ...admin, wrap(catalog.runImport)); // réimporte une saison

// ---------------------------------------------------------------------------
// Ligues de pronostics (il faut être connecté)
// ---------------------------------------------------------------------------
router.get('/leagues', requireAuth, wrap(leagues.listMine));
router.post('/leagues', requireAuth, requireBody('name', 'series'), wrap(leagues.create));
router.post('/leagues/join', requireAuth, requireBody('code'), wrap(leagues.join));
router.delete('/leagues/:id/members/me', requireAuth, wrap(leagues.leave));
router.get('/leagues/:id/ranking', requireAuth, wrap(leagues.ranking));

// ---------------------------------------------------------------------------
// Pronostics (il faut être connecté)
// ---------------------------------------------------------------------------
router.get('/predictions', requireAuth, wrap(predictions.listMine));
router.post('/predictions', requireAuth, requireBody('leagueId', 'raceId', 'p1EntryId', 'p2EntryId', 'p3EntryId'), wrap(predictions.upsert));
router.put('/predictions/:id', requireAuth, requireBody('p1EntryId', 'p2EntryId', 'p3EntryId'), wrap(predictions.update));
router.delete('/predictions/:id', requireAuth, wrap(predictions.remove));

module.exports = router;
