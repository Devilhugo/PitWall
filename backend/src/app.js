/**
 * Construction de l'application Express (séparée de server.js pour faciliter les tests).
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

app.use(helmet());
app.use(cors());
app.use(express.json({ limit: '100kb' }));

app.get('/health', (_req, res) => res.json({ status: 'ok' }));
// Photos des voitures (Wikimedia Commons). Le nom de fichier change avec l'image : cache long sans risque.
app.use('/media', express.static(path.join(__dirname, '../public'), { maxAge: '30d', immutable: true }));
app.use('/api-docs', swaggerUi.serve, swaggerUi.setup(swaggerSpec, { customSiteTitle: 'PitWall API' }));
app.use('/api', routes);

app.use(notFound);
app.use(errorHandler);

module.exports = app;
