/**
 * Erreur HTTP métier : porte un code de statut et un code d'erreur lisible par le front.
 */
const DEFAULT_CODES = { 400: 'BAD_REQUEST', 401: 'UNAUTHORIZED', 403: 'FORBIDDEN', 404: 'NOT_FOUND', 409: 'CONFLICT' };

class HttpError extends Error {
  constructor(status, message, code = undefined) {
    super(message);
    this.status = status;
    this.code = code || DEFAULT_CODES[status] || 'ERROR';
  }
}

module.exports = HttpError;
