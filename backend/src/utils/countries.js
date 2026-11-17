/**
 * Traduction des pays en français pour l'affichage.
 * Les sources ne s'accordent pas : Jolpica donne un nom ou une nationalité en anglais
 * ("United Kingdom", "British"), Wikipedia un code de drapeau ("GBR", "GER" ou "DEU").
 * Chaque ligne liste toutes les variantes connues d'un même pays.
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

const BY_ALIAS = new Map(COUNTRIES.flatMap(([fr, ...aliases]) => aliases.map((a) => [a.toLowerCase(), fr])));

/** Nom français du pays, ou la valeur d'origine si elle est inconnue (jamais d'erreur). */
function frenchCountry(value) {
  if (!value) return null;
  return BY_ALIAS.get(String(value).trim().toLowerCase()) ?? value;
}

module.exports = { frenchCountry };
