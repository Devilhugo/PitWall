/**
 * server.js — point d'entrée du back (c'est ce fichier que lance `npm start`).
 *
 * Il fait deux choses :
 *  1. démarrer le serveur HTTP sur le port configuré (3000 par défaut) ;
 *  2. lancer la mise à jour automatique des données (calendrier et résultats réels).
 */
const app = require('./app');
const config = require('./config/env');
const { startAutoRefresh } = require('./services/auto-refresh.service');

app.listen(config.port, () => {
  console.log(`PitWall API → http://localhost:${config.port}/api`);
  console.log(`Documentation Swagger → http://localhost:${config.port}/api-docs`);
  startAutoRefresh();
});
