/**
 * wikitext.js — lit le "wikitexte", c'est-à-dire le code source brut d'un article Wikipedia.
 *
 * Le WEC n'a pas d'API publique : on récupère donc les engagés et les résultats dans les tableaux
 * des articles Wikipedia. Rappel de la syntaxe d'un tableau wiki :
 *
 *   {| class="wikitable"        ← début du tableau
 *   ! Pos !! Pilote             ← ligne d'en-tête (cellules séparées par !!)
 *   |-                          ← nouvelle ligne
 *   | 1 || [[Sébastien Buemi]]  ← cellules séparées par ||
 *   | rowspan="2" | Toyota      ← attributs | contenu (rowspan = la cellule occupe 2 lignes)
 *   |}                          ← fin du tableau
 *
 * Autres balisages courants : [[Article|texte affiché]] (lien), {{modèle|…}} (modèle),
 * '''gras''', <ref>…</ref> (note de bas de page).
 */

/** Supprime le bloc qui commence à `start` par "{{" en comptant les accolades (gère les {{…}} imbriqués). */
function removeTemplateAt(text, start) {
  let depth = 0;
  let end = start;
  for (; end < text.length; end += 1) {
    if (text.startsWith('{{', end)) {
      depth += 1;
      end += 1;
    } else if (text.startsWith('}}', end)) {
      depth -= 1;
      end += 1;
      if (depth === 0) break;
    }
  }
  return text.slice(0, start) + text.slice(end + 1);
}

/**
 * Retire les commentaires, les références et les notes {{efn|…}}.
 * Ils peuvent contenir des caractères | qui casseraient le découpage des cellules.
 */
function stripNoise(text) {
  let out = text;
  out = out.replace(/<!--[\s\S]*?-->/g, ''); // <!-- commentaire -->
  out = out.replace(/<ref[^>]*\/>/g, ''); // <ref name="x" />
  out = out.replace(/<ref[^>]*>[\s\S]*?<\/ref>/g, ''); // <ref>…</ref>

  // {{efn|…}} peut contenir d'autres modèles : une expression régulière ne suffit pas.
  let start = out.indexOf('{{efn');
  while (start !== -1) {
    out = removeTemplateAt(out, start);
    start = out.indexOf('{{efn');
  }
  return out;
}

/**
 * Position du premier "|" qui n'est pas à l'intérieur d'un [[lien]] ou d'un {{modèle}}, ou -1.
 * Exemple : 'align="center" | [[A|B]]' → position du | après "center".
 */
function topLevelPipe(cell) {
  let depth = 0; // nombre de [[ ou {{ ouverts
  for (let i = 0; i < cell.length; i += 1) {
    if (cell.startsWith('[[', i) || cell.startsWith('{{', i)) {
      depth += 1;
      i += 1;
    } else if (cell.startsWith(']]', i) || cell.startsWith('}}', i)) {
      depth -= 1;
      i += 1;
    } else if (cell[i] === '|' && depth === 0) {
      return i;
    }
  }
  return -1;
}

/** Lit un attribut numérique comme rowspan="3" dans le texte des attributs (1 par défaut). */
function readSpan(attrs, name) {
  const match = attrs.match(new RegExp(`${name}\\s*=\\s*"?(\\d+)`));
  if (match) return Number(match[1]);
  return 1;
}

/**
 * Sépare les attributs du contenu d'une cellule.
 * 'rowspan="3" | Toyota' → { text: 'Toyota', rowspan: 3, colspan: 1 }
 */
function parseCell(raw) {
  const pipe = topLevelPipe(raw);

  // Ce qui précède le | est-il bien une liste d'attributs (nom=valeur) et pas du contenu ?
  let hasAttributes = false;
  let attrs = '';
  if (pipe !== -1) {
    attrs = raw.slice(0, pipe);
    const looksLikeAttributes = /^[\s\w-]*(=|nowrap)/.test(attrs);
    const containsMarkup = /\[\[|\{\{/.test(attrs);
    hasAttributes = looksLikeAttributes && !containsMarkup;
  }

  if (!hasAttributes) {
    return { text: raw.trim(), rowspan: 1, colspan: 1 };
  }
  return {
    text: raw.slice(pipe + 1).trim(),
    rowspan: readSpan(attrs, 'rowspan'),
    colspan: readSpan(attrs, 'colspan'),
  };
}

/** Découpe le texte d'un tableau en lignes de cellules "brutes" (avant gestion des rowspan/colspan). */
function readRawRows(tableText) {
  const rows = [];
  let current = null; // ligne en cours de lecture

  for (const line of tableText.split('\n')) {
    const isTableStartOrEnd = line.startsWith('{|') || line.startsWith('|+') || line.startsWith('|}');
    if (isTableStartOrEnd) continue;

    if (line.startsWith('|-')) {
      current = null; // la ligne suivante commencera une nouvelle ligne du tableau
    } else if (line.startsWith('|') || line.startsWith('!')) {
      if (!current) {
        current = [];
        rows.push(current);
      }
      // Les en-têtes (!) peuvent séparer leurs cellules par !! ou ||, les cellules normales par ||.
      const separator = line.startsWith('!') ? /!!|\|\|/ : /\|\|/;
      const cells = line.slice(1).split(separator).map(parseCell);
      current.push(...cells);
    } else if (current && current.length > 0) {
      // Une cellule écrite sur plusieurs lignes : on ajoute la ligne à la dernière cellule.
      current[current.length - 1].text += `\n${line}`;
    }
  }
  return rows;
}

/**
 * Transforme un tableau wiki en grille de textes, comme il s'affiche à l'écran :
 * les cellules fusionnées (rowspan/colspan) sont recopiées dans chaque case qu'elles couvrent.
 * Toutes les lignes ont donc leurs colonnes au même endroit.
 */
function parseWikiTable(tableText) {
  const rawRows = readRawRows(tableText);
  const grid = [];
  // carryOver[colonne] = cellule venue d'une ligne précédente (rowspan) qui doit encore remplir des lignes.
  const carryOver = [];

  for (const cells of rawRows) {
    const row = [];

    // Recopie les cellules des lignes du dessus qui "descendent" jusqu'à cette colonne.
    const fillCarriedCells = () => {
      while (carryOver[row.length] && carryOver[row.length].remaining > 0) {
        const carried = carryOver[row.length];
        carried.remaining -= 1;
        row.push(carried.text);
      }
    };

    for (const cell of cells) {
      fillCarriedCells();
      for (let c = 0; c < cell.colspan; c += 1) {
        if (cell.rowspan > 1) {
          carryOver[row.length] = { text: cell.text, remaining: cell.rowspan - 1 };
        }
        row.push(cell.text);
      }
    }
    fillCarriedCells();
    grid.push(row);
  }
  return grid;
}

/**
 * Renvoie le texte du premier tableau "wikitable" situé après un titre de section.
 * Exemple : tableAfter(article, '== Calendar ==')
 * (Les tableaux de mise en page, sans class="wikitable", sont ignorés.)
 */
function tableAfter(text, heading) {
  const headingIndex = text.indexOf(heading);
  if (headingIndex === -1) throw new Error(`Section introuvable : ${heading}`);

  const pattern = /\{\|\s*class="wikitable/g;
  pattern.lastIndex = headingIndex; // on cherche à partir du titre
  const match = pattern.exec(text);
  if (!match) throw new Error(`Aucun tableau après : ${heading}`);
  const begin = match.index;

  // On avance jusqu'au |} qui ferme CE tableau (il peut contenir d'autres tableaux).
  let depth = 0;
  for (let i = begin; i < text.length; i += 1) {
    if (text.startsWith('{|', i)) {
      depth += 1;
    } else if (text.startsWith('|}', i)) {
      depth -= 1;
      if (depth === 0) return text.slice(begin, i + 2);
    }
  }
  throw new Error(`Tableau non terminé après : ${heading}`);
}

/** Code pays du premier drapeau d'une cellule : '{{flagicon|FRA}} Toto' → 'FRA' (ou null). */
function flagOf(cell) {
  const match = cell.match(/\{\{flagicon\|([A-Z]{3})/);
  return match ? match[1] : null;
}

/** Article visé par le premier lien d'une cellule : '[[Toyota GR010#Hybrid|GR010]]' → 'Toyota GR010' (ou null). */
function linkTarget(cell) {
  const match = cell.match(/\[\[([^\]|#]+)/);
  return match ? match[1].trim() : null;
}

/** Texte visible d'une cellule, sans aucun balisage : "{{flagicon|FRA}} [[A|'''B''']]" → "B". */
function plain(cell) {
  return cell
    .replace(/\{\{[^{}]*\}\}/g, '') // supprime les modèles {{…}}
    .replace(/\[\[(?:[^|\]]*\|)?([^\]]*)\]\]/g, '$1') // [[Article|texte]] → texte
    .replace(/'{2,}/g, '') // supprime '' (italique) et ''' (gras)
    .replace(/<[^>]+>/g, ' ') // supprime les balises HTML (<br> etc.)
    .replace(/\s+/g, ' ') // espaces multiples → un seul
    .trim();
}

/** Transforme un nom en identifiant simple : "Sébastien Buemi" → "sebastien-buemi". */
function slug(text) {
  return text
    .normalize('NFD').replace(/[̀-ͯ]/g, '') // retire les accents
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-') // tout ce qui n'est pas lettre/chiffre → tiret
    .replace(/^-|-$/g, ''); // pas de tiret au début ni à la fin
}

module.exports = { stripNoise, parseWikiTable, tableAfter, flagOf, linkTarget, plain, slug };
