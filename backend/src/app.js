/**
 * app.js — fabrique l'application Express (le "serveur web" de l'API).
 *
 * Ce fichier ne démarre PAS le serveur : il se contente de le configurer.
 * Le démarrage se fait dans server.js. Les séparer permet de tester l'app sans ouvrir de port.
 *
 * Une requête traverse les étapes ci-dessous DANS L'ORDRE (on appelle ça des "middlewares") :
 *   sécurité → lecture du JSON → route correspondante → sinon 404 → gestion des erreurs.
 */
const path = require('path');
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const swaggerUi = require('swagger-ui-express');

const swaggerSpec = require('./config/swagger');
const routes = require('./routes');
const { notFound, errorHandler } = require('./middlewares/errorHandler');

const app = express();

// 1. Sécurité
app.use(helmet()); // ajoute des en-têtes HTTP de sécurité standard
app.use(cors()); // autorise les appels depuis un autre domaine (utile en développement)

// 2. Lit le corps des requêtes JSON et le met dans req.body (100 Ko maximum)
app.use(express.json({ limit: '100kb' }));

// 3. Petite route pour vérifier que le serveur est en vie
app.get('/health', (req, res) => {
  res.json({ status: 'ok' });
});

// 4. Photos des voitures (fichiers du dossier public/).
//    Le nom d'un fichier change quand la photo change : le téléphone peut donc la garder 30 jours en cache.
const publicFolder = path.join(__dirname, '../public');
app.use('/media', express.static(publicFolder, { maxAge: '30d', immutable: true }));

// 5. Documentation interactive de l'API (Swagger) sur /api-docs
app.use('/api-docs', swaggerUi.serve, swaggerUi.setup(swaggerSpec, { customSiteTitle: 'PitWall API' }));

// 6. Toutes les routes de l'API, préfixées par /api (voir routes/index.js)
app.use('/api', routes);

// 7. Aucune route n'a répondu : erreur 404
app.use(notFound);

// 8. Toute erreur levée plus haut arrive ici et devient une réponse JSON propre
app.use(errorHandler);

module.exports = app;
