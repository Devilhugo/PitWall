/**
 * Accès HTTP aux sources publiques (Jolpica, OpenF1, fiawec.com, Wikipedia).
 * Un User-Agent explicite est demandé par Wikimedia ; les erreurs HTTP deviennent des exceptions.
 */
const HEADERS = { 'User-Agent': 'PitWall/0.1 (projet étudiant ; données à usage pédagogique)' };
const TIMEOUT_MS = 30_000;
const MAX_RETRIES = 4;

const sleep = (ms) => new Promise((resolve) => { setTimeout(resolve, ms); });

/**
 * GET avec reprise sur "429 Too Many Requests" / 503 : on attend le délai indiqué par Retry-After
 * (sinon 2 s, 4 s, 8 s…) avant de réessayer. Les autres erreurs HTTP sont levées immédiatement.
 */
async function request(url) {
  for (let attempt = 0; ; attempt += 1) {
    const res = await fetch(url, { headers: HEADERS, signal: AbortSignal.timeout(TIMEOUT_MS) });
    if (res.ok) return res;
    if (![429, 503].includes(res.status) || attempt >= MAX_RETRIES) throw new Error(`${url} → HTTP ${res.status}`);
    const retryAfter = Number(res.headers.get('retry-after'));
    await sleep(Number.isFinite(retryAfter) && retryAfter > 0 ? retryAfter * 1000 : 2000 * 2 ** attempt);
  }
}

const getText = async (url) => (await request(url)).text();
const getJson = async (url) => (await request(url)).json();
const getBuffer = async (url) => Buffer.from(await (await request(url)).arrayBuffer());

module.exports = { sleep, getText, getJson, getBuffer };
