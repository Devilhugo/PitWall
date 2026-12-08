/**
 * countries.js — traduit un pays en français pour l'affichage.
 *
 * Chaque source écrit les pays à sa façon :
 *  - Jolpica (F1) donne un nom ou une nationalité en anglais : "United Kingdom", "British" ;
 *  - Wikipedia (WEC) donne un code de drapeau : "GBR", "GER" ou "DEU".
 * Chaque ligne du tableau ci-dessous contient : [nom français, puis toutes les façons de l'écrire].
 */
const COUNTRIES = [
  ['Allemagne', 'DEU', 'GER', 'Germany', 'German'],
  ['Arabie saoudite', 'SAU', 'Saudi Arabia', 'Saudi'],
  ['Argentine', 'ARG', 'Argentina', 'Argentine', 'Argentinian'],
  ['Australie', 'AUS', 'Australia', 'Australian'],
  ['Autriche', 'AUT', 'Austria', 'Austrian'],
  ['Azerbaïdjan', 'AZE', 'Azerbaijan'],
  ['Bahreïn', 'BHR', 'Bahrain'],
  ['Belgique', 'BEL', 'Belgium', 'Belgian'],
  ['Brésil', 'BRA', 'Brazil', 'Brazilian'],
  ['Canada', 'CAN', 'Canada', 'Canadian'],
  ['Chine', 'CHN', 'China', 'Chinese'],
  ['Colombie', 'COL', 'Colombia', 'Colombian'],
  ['Danemark', 'DNK', 'DEN', 'Denmark', 'Danish'],
  ['Émirats arabes unis', 'ARE', 'UAE', 'United Arab Emirates', 'Emirati'],
  ['Espagne', 'ESP', 'Spain', 'Spanish'],
  ['États-Unis', 'USA', 'United States', 'American'],
  ['Finlande', 'FIN', 'Finland', 'Finnish'],
  ['France', 'FRA', 'France', 'French'],
  ['Hong Kong', 'HKG', 'Hong Kong'],
  ['Hongrie', 'HUN', 'Hungary', 'Hungarian'],
  ['Indonésie', 'INA', 'IDN', 'Indonesia', 'Indonesian'],
  ['Irlande', 'IRL', 'Ireland', 'Irish'],
  ['Italie', 'ITA', 'Italy', 'Italian'],
  ['Japon', 'JPN', 'Japan', 'Japanese'],
  ['Malaisie', 'MAS', 'MYS', 'Malaysia', 'Malaysian'],
  ['Mexique', 'MEX', 'Mexico', 'Mexican'],
  ['Monaco', 'MON', 'MCO', 'Monaco', 'Monegasque'],
  ['Nouvelle-Zélande', 'NZL', 'New Zealand', 'New Zealander'],
  ['Pays-Bas', 'NLD', 'NED', 'NDL', 'Netherlands', 'Dutch'],
  ['Pologne', 'POL', 'Poland', 'Polish'],
  ['Portugal', 'POR', 'PRT', 'Portugal', 'Portuguese'],
  ['Qatar', 'QAT', 'Qatar', 'Qatari'],
  ['Royaume-Uni', 'GBR', 'UK', 'United Kingdom', 'Great Britain', 'British', 'English', 'Scottish', 'Welsh'],
  ['Singapour', 'SGP', 'SIN', 'Singapore'],
  ['Afrique du Sud', 'RSA', 'ZAF', 'South Africa', 'South African'],
  ['Suède', 'SWE', 'Sweden', 'Swedish'],
  ['Suisse', 'CHE', 'SUI', 'Switzerland', 'Swiss'],
  ['Thaïlande', 'THA', 'Thailand', 'Thai'],
  ['Turquie', 'TUR', 'Turkey', 'Türkiye', 'Turkish'],
];

// Dictionnaire "variante en minuscules" -> "nom français", construit une seule fois au chargement.
// Exemple : "gbr" -> "Royaume-Uni", "british" -> "Royaume-Uni".
const FRENCH_NAME_BY_ALIAS = new Map();
for (const [frenchName, ...aliases] of COUNTRIES) {
  for (const alias of aliases) {
    FRENCH_NAME_BY_ALIAS.set(alias.toLowerCase(), frenchName);
  }
}

/**
 * Nom français du pays. Si le pays est inconnu, renvoie la valeur reçue telle quelle (jamais d'erreur).
 * Exemple : frenchCountry('British') -> 'Royaume-Uni'
 */
function frenchCountry(value) {
  if (!value) return null;
  const key = String(value).trim().toLowerCase();
  if (FRENCH_NAME_BY_ALIAS.has(key)) {
    return FRENCH_NAME_BY_ALIAS.get(key);
  }
  return value;
}

module.exports = { frenchCountry };
