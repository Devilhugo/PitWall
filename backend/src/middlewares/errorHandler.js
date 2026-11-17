/**
 * Gestion centralisée des erreurs : format de réponse unique { error: { code, message } }.
 */
const HttpError = require('../utils/httpError');

// Codes d'erreur PostgreSQL traduits en erreurs HTTP compréhensibles.
const PG_ERRORS = {
  23505: [409, 'Cette ressource existe déjà'],
  23503: [400, 'Référence vers une ressource inexistante'],
  23514: [400, 'Donnée invalide'],
  '22P02': [400, 'Format de donnée invalide'],
};

function notFound(req, _res, next) {
  next(new HttpError(404, `Route introuvable : ${req.method} ${req.originalUrl}`));
}

// Express reconnaît un middleware d'erreur à ses 4 paramètres.
// eslint-disable-next-line no-unused-vars
function errorHandler(err, _req, res, _next) {
  // 23503 au DELETE : la ligne est encore utilisée ailleurs (ex. équipe avec des voitures engagées).
  const stillReferenced = err.code === '23503' && /still referenced/.test(err.detail ?? '');
  const known = err instanceof HttpError
    ? err
    : (stillReferenced && new HttpError(409, "Ressource encore utilisée : supprimez d'abord ce qui en dépend"))
      || (PG_ERRORS[err.code] && new HttpError(...PG_ERRORS[err.code]));

  if (known) return res.status(known.status).json({ error: { code: known.code, message: known.message } });

  console.error(err);
  return res.status(500).json({ error: { code: 'INTERNAL', message: 'Erreur interne du serveur' } });
}

module.exports = { notFound, errorHandler };
