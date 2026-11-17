/**
 * Enveloppe un contrôleur async pour transmettre ses erreurs au middleware d'erreurs,
 * ce qui évite de répéter un try/catch dans chaque route.
 */
module.exports = (handler) => (req, res, next) => Promise.resolve(handler(req, res, next)).catch(next);
