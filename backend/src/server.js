/**
 * Point d'entrée : démarre le serveur HTTP et l'actualisation automatique des données réelles.
 */
const app = require('./app');
const config = require('./config/env');
const { startAutoRefresh } = require('./services/auto-refresh.service');

app.listen(config.port, () => {
  console.log(`PitWall API → http://localhost:${config.port}/api`);
  console.log(`Documentation Swagger → http://localhost:${config.port}/api-docs`);
  startAutoRefresh();
});
