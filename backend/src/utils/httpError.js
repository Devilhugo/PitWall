/**
 * httpError.js — une erreur qui sait quelle réponse HTTP renvoyer.
 *
 * Dans un contrôleur, on écrit par exemple :
 *     throw new HttpError(404, 'Course introuvable');
 * et le gestionnaire d'erreurs (middlewares/errorHandler.js) renverra au client :
 *     404  { "error": { "code": "NOT_FOUND", "message": "Course introuvable" } }
 *
 * Le `code` est un mot-clé stable que l'app mobile peut tester (ex. "TOKEN_EXPIRED").
 */

// Code utilisé quand on n'en précise pas
const DEFAULT_CODES = {
  400: 'BAD_REQUEST',
  401: 'UNAUTHORIZED',
  403: 'FORBIDDEN',
  404: 'NOT_FOUND',
  409: 'CONFLICT',
};

class HttpError extends Error {
  /**
   * @param {number} status code HTTP (400, 404…)
   * @param {string} message texte lisible par un humain
   * @param {string} [code] mot-clé pour le front (facultatif)
   */
  constructor(status, message, code) {
    super(message);
    this.status = status;
    this.code = code || DEFAULT_CODES[status] || 'ERROR';
  }
}

module.exports = HttpError;
