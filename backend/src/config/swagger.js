/**
 * Chargement de la spécification OpenAPI (docs/openapi.yaml) servie par Swagger UI.
 * Approche "contract first" : le YAML est la référence partagée entre le front et le back.
 */
const fs = require('fs');
const path = require('path');
const YAML = require('yaml');

const specPath = path.join(__dirname, '../../docs/openapi.yaml');
module.exports = YAML.parse(fs.readFileSync(specPath, 'utf8'));
