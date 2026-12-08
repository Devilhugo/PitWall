/**
 * asyncHandler.js — fait remonter les erreurs des contrôleurs "async" jusqu'au gestionnaire d'erreurs.
 *
 * Express (version 4) ne voit pas tout seul les erreurs levées dans une fonction async.
 * Sans cette enveloppe, il faudrait écrire un try/catch dans chaque contrôleur.
 *
 * Utilisation dans les routes :   router.get('/races', wrap(races.list));
 */
function wrap(handler) {
  return function wrappedHandler(req, res, next) {
    Promise.resolve(handler(req, res, next)).catch(next); // en cas d'erreur → next(err)
  };
}

module.exports = wrap;
