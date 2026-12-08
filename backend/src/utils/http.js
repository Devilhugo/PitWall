/**
 * http.js — télécharge des pages ou des données sur Internet (Jolpica, OpenF1, fiawec.com, Wikipedia).
 *
 * Particularités :
 *  - on s'identifie avec un User-Agent (Wikipedia l'exige pour les robots) ;
 *  - si le site répond "trop de requêtes" (429) ou "indisponible" (503), on attend puis on réessaie ;
 *  - toute autre erreur HTTP devient une exception.
 */
const HEADERS = { 'User-Agent': 'PitWall/0.1 (projet étudiant ; données à usage pédagogique)' };
const TIMEOUT_MS = 30_000; // on abandonne une requête au bout de 30 secondes
const MAX_RETRIES = 4; // nombre maximum de nouvelles tentatives

/** Attend `ms` millisecondes. Exemple : await sleep(1000) attend 1 seconde. */
function sleep(ms) {
  return new Promise((resolve) => {
    setTimeout(resolve, ms);
  });
}

/**
 * Fait un GET et renvoie la réponse si elle est correcte (code 2xx).
 * Sur 429/503, attend le délai demandé par le site (en-tête Retry-After),
 * sinon 2 s, puis 4 s, puis 8 s… avant de réessayer.
 */
async function request(url) {
  let attempt = 0;
  while (true) {
    const res = await fetch(url, { headers: HEADERS, signal: AbortSignal.timeout(TIMEOUT_MS) });
    if (res.ok) {
      return res;
    }

    const canRetry = res.status === 429 || res.status === 503;
    if (!canRetry || attempt >= MAX_RETRIES) {
      throw new Error(`${url} → HTTP ${res.status}`);
    }

    const retryAfterSeconds = Number(res.headers.get('retry-after'));
    let waitMs;
    if (Number.isFinite(retryAfterSeconds) && retryAfterSeconds > 0) {
      waitMs = retryAfterSeconds * 1000;
    } else {
      waitMs = 2000 * 2 ** attempt; // 2 s, 4 s, 8 s, 16 s
    }
    await sleep(waitMs);
    attempt += 1;
  }
}

/** Télécharge une page et renvoie son texte (HTML, wikitexte…). */
async function getText(url) {
  const res = await request(url);
  return res.text();
}

/** Télécharge du JSON et renvoie l'objet JavaScript correspondant. */
async function getJson(url) {
  const res = await request(url);
  return res.json();
}

/** Télécharge un fichier binaire (une image par exemple). */
async function getBuffer(url) {
  const res = await request(url);
  const bytes = await res.arrayBuffer();
  return Buffer.from(bytes);
}

module.exports = { sleep, getText, getJson, getBuffer };
