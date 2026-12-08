/**
 * errorHandler.js — transforme toute erreur en réponse JSON au format unique :
 *     { "error": { "code": "NOT_FOUND", "message": "Course introuvable" } }
 */
const HttpError = require('../utils/httpError');

// Certaines erreurs de PostgreSQL ont un sens clair pour le client : on les traduit.
// (La liste complète des codes : https://www.postgresql.org/docs/current/errcodes-appendix.html)
const POSTGRES_ERRORS = {
  23505: { status: 409, message: 'Cette ressource existe déjà' }, // doublon (contrainte UNIQUE)
  23503: { status: 400, message: 'Référence vers une ressource inexistante' }, // clé étrangère invalide
  23514: { status: 400, message: 'Donnée invalide' }, // contrainte CHECK non respectée
  '22P02': { status: 400, message: 'Format de donnée invalide' }, // ex. du texte à la place d'un nombre
};

/** Placé après toutes les routes : si on arrive ici, c'est qu'aucune route ne correspond. */
function notFound(req, res, next) {
  next(new HttpError(404, `Route introuvable : ${req.method} ${req.originalUrl}`));
}

/** Convertit une erreur quelconque en HttpError si on sait l'expliquer au client, sinon renvoie null. */
function toHttpError(err) {
  if (err instanceof HttpError) {
    return err;
  }

  // Erreur 23503 pendant un DELETE : la ligne est encore utilisée ailleurs
  // (ex. supprimer une équipe qui a encore des voitures engagées).
  const isStillReferenced = err.code === '23503' && /still referenced/.test(err.detail || '');
  if (isStillReferenced) {
    return new HttpError(409, "Ressource encore utilisée : supprimez d'abord ce qui en dépend");
  }

  const known = POSTGRES_ERRORS[err.code];
  if (known) {
    return new HttpError(known.status, known.message);
  }
  return null;
}

// Express reconnaît un gestionnaire d'erreurs au fait qu'il a 4 paramètres (err, req, res, next).
// eslint-disable-next-line no-unused-vars
function errorHandler(err, req, res, next) {
  const httpError = toHttpError(err);
  if (httpError) {
    return res.status(httpError.status).json({ error: { code: httpError.code, message: httpError.message } });
  }

  // Erreur imprévue (bug) : on l'affiche dans la console du serveur, mais on ne donne aucun détail au client.
  console.error(err);
  return res.status(500).json({ error: { code: 'INTERNAL', message: 'Erreur interne du serveur' } });
}

module.exports = { notFound, errorHandler };
