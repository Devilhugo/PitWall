/**
 * swagger.js — charge la documentation de l'API (fichier docs/openapi.yaml).
 *
 * Ce fichier YAML décrit chaque route (paramètres, réponses). Swagger UI l'affiche
 * sous forme de page web interactive sur /api-docs.
 */
const fs = require('fs');
const path = require('path');
const YAML = require('yaml');

const specPath = path.join(__dirname, '../../docs/openapi.yaml');
const specText = fs.readFileSync(specPath, 'utf8');

module.exports = YAML.parse(specText);
