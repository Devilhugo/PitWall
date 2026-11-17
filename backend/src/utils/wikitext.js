/**
 * Analyse du wikitexte (source brute des articles Wikipedia) : tableaux, liens, drapeaux.
 * Utilisé pour le WEC (pas d'API publique) et pour retrouver les articles des voitures.
 */

/** Retire les références, notes et commentaires (ils peuvent contenir des | et casser les cellules). */
function stripNoise(text) {
  let out = text.replace(/<!--[\s\S]*?-->/g, '')
    .replace(/<ref[^>]*\/>/g, '')
    .replace(/<ref[^>]*>[\s\S]*?<\/ref>/g, '');
  // {{efn|…}} peut contenir des modèles imbriqués : on retire par comptage d'accolades.
  for (let start = out.indexOf('{{efn'); start !== -1; start = out.indexOf('{{efn')) {
    let depth = 0;
    let end = start;
    for (; end < out.length; end += 1) {
      if (out.startsWith('{{', end)) {
        depth += 1;
        end += 1;
      } else if (out.startsWith('}}', end)) {
        depth -= 1;
        end += 1;
        if (depth === 0) break;
      }
    }
    out = out.slice(0, start) + out.slice(end + 1);
  }
  return out;
}

/** Position du premier | hors [[…]] et {{…}}, ou -1. */
function topLevelPipe(cell) {
  let depth = 0;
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

/** Sépare les attributs (rowspan="3" align="center") du contenu d'une cellule. */
function parseCell(raw) {
  const pipe = topLevelPipe(raw);
  const attrs = pipe === -1 ? '' : raw.slice(0, pipe);
  const looksLikeAttrs = pipe !== -1 && /^[\s\w-]*(=|nowrap)/.test(attrs) && !/\[\[|\{\{/.test(attrs);
  const content = looksLikeAttrs ? raw.slice(pipe + 1) : raw;
  const span = (name) => Number((looksLikeAttrs && attrs.match(new RegExp(`${name}\\s*=\\s*"?(\\d+)`)))?.[1] ?? 1);
  return { text: content.trim(), rowspan: span('rowspan'), colspan: span('colspan') };
}

/**
 * Transforme un tableau wiki en grille de chaînes, rowspan/colspan "dépliés" :
 * chaque ligne a toutes ses colonnes, comme le tableau affiché.
 */
function parseWikiTable(tableText) {
  const rawRows = [];
  let current = null;
  for (const line of tableText.split('\n')) {
    if (line.startsWith('{|') || line.startsWith('|+') || line.startsWith('|}')) continue;
    if (line.startsWith('|-')) {
      current = null;
    } else if (line.startsWith('|') || line.startsWith('!')) {
      if (!current) {
        current = [];
        rawRows.push(current);
      }
      const separator = line.startsWith('!') ? /!!|\|\|/ : /\|\|/;
      current.push(...line.slice(1).split(separator).map(parseCell));
    } else if (current?.length) {
      current[current.length - 1].text += `\n${line}`; // contenu sur plusieurs lignes
    }
  }

  const grid = [];
  const pending = []; // pending[col] = { text, remaining }
  for (const cells of rawRows) {
    const row = [];
    const fillPending = () => {
      while (pending[row.length]?.remaining > 0) {
        pending[row.length].remaining -= 1;
        row.push(pending[row.length].text);
      }
    };
    for (const cell of cells) {
      fillPending();
      for (let c = 0; c < cell.colspan; c += 1) {
        if (cell.rowspan > 1) pending[row.length] = { text: cell.text, remaining: cell.rowspan - 1 };
        row.push(cell.text);
      }
    }
    fillPending();
    grid.push(row);
  }
  return grid;
}

/**
 * Extrait le premier tableau "wikitable" qui suit un titre de section.
 * (Les classements sont imbriqués dans un tableau de mise en page sans classe : on l'ignore.)
 */
function tableAfter(text, heading) {
  const at = text.indexOf(heading);
  if (at === -1) throw new Error(`Section introuvable : ${heading}`);
  const pattern = /\{\|\s*class="wikitable/g;
  pattern.lastIndex = at;
  const begin = pattern.exec(text)?.index;
  if (begin === undefined) throw new Error(`Aucun tableau après : ${heading}`);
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

/** Code pays du premier {{flagicon|XXX}} d'une cellule. */
const flagOf = (cell) => cell.match(/\{\{flagicon\|([A-Z]{3})/)?.[1] ?? null;

/** Article visé par le premier lien [[Article#section|texte]] d'une cellule (sans la section). */
const linkTarget = (cell) => cell.match(/\[\[([^\]|#]+)/)?.[1]?.trim() ?? null;

/** Texte affiché d'une cellule, sans balisage (liens, modèles, gras, balises). */
function plain(cell) {
  return cell.replace(/\{\{[^{}]*\}\}/g, '')
    .replace(/\[\[(?:[^|\]]*\|)?([^\]]*)\]\]/g, '$1')
    .replace(/'{2,}/g, '')
    .replace(/<[^>]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/** "Sébastien Buemi" -> "sebastien-buemi" */
const slug = (s) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
  .replace(/[^a-z0-9]+/g, '-')
  .replace(/^-|-$/g, '');

module.exports = { stripNoise, parseWikiTable, tableAfter, flagOf, linkTarget, plain, slug };
