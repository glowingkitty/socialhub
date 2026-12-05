#!/usr/bin/env node
// Build the Europe-wide community spaces manifest (hackerspaces, makerspaces, fab labs and
// queer community centres) from open data, or validate an existing manifest.
//
// Usage:
//   node scripts/community-catalog/build-spaces.mjs [--offline] [--max-age-hours 24] \
//        [--countries DE,AT,...] --out catalog/community-spaces-europe.json
//   node scripts/community-catalog/build-spaces.mjs --check catalog/community-spaces-europe.json
//
// Sources and licences (details: docs/reports/community-spaces-europe.md):
//   - OpenStreetMap via the Overpass API: ODbL-1.0 (https://www.openstreetmap.org/copyright).
//     Listings derived from it must show "© OpenStreetMap contributors"; the derived database
//     is share-alike (ODbL). Nine Europe-wide Overpass queries (one per tag filter), run one
//     after another with a generic User-Agent.
//   - Wikidata SPARQL: CC0-1.0 (https://www.wikidata.org/wiki/Wikidata:Copyright).
//   - SpaceAPI endpoints listed in https://github.com/SpaceApi/directory: facts the spaces
//     publish about themselves for machine use ("operator-published facts").
//   - Operator websites: facts only, for the hand-checked listings and the reviewed
//     supplement below ("operator-published facts").
//   - hackerspaces.org wiki: no licence stated, so it only removes places it marks closed or
//     planned; it never adds a listing or a fact.
//   - Nominatim (OSM data, ODbL-1.0): fills missing city/address at most once per second,
//     every answer cached.
// map.all.space is not used: it publishes no data licence and is itself built from the
// SpaceAPI directory, fablabs.io and hackerspaces.org.
//
// Raw downloads are cached under .local/community-catalog/sources/ (gitignored) and reused for
// --max-age-hours; --offline reads only that cache. Review the manifest diff before importing. Descriptions are written from a template, never copied. No media.
// Node 24, no dependencies.

import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync, existsSync, statSync } from 'node:fs';
import { request } from 'node:https';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const CACHE = join(ROOT, '.local/community-catalog/sources');
const EXISTING = join(ROOT, 'catalog/community-germany-2026-12.json');
const UA = 'community-catalog-import/1.0';
const TODAY = new Date().toISOString().slice(0, 10);

const OSM = { name: 'OpenStreetMap', licence: 'ODbL-1.0' };
const WIKIDATA = { name: 'Wikidata', licence: 'CC0-1.0' };
const SPACEAPI = { name: 'SpaceAPI', licence: 'operator-published facts' };
const OPERATOR_LICENCE = 'operator-published facts';
const CATEGORIES = ['Hackerspace', 'Makerspace', 'Fab lab', 'Queer centre'];
const DESCRIPTION = {
  Hackerspace: 'Hackerspace',
  Makerspace: 'Makerspace',
  'Fab lab': 'Fab lab',
  'Queer centre': 'Queer community centre',
};

// Geographic Europe. Russia, Belarus and Turkey are left out (see the report). Boxes are
// south, north, west, east; France is metropolitan France with Corsica, the Netherlands the
// European part.
const COUNTRIES = {
  AD: ['Andorra', 42.42, 42.66, 1.4, 1.79], AL: ['Albania', 39.64, 42.67, 19.0, 21.06],
  AT: ['Austria', 46.37, 49.03, 9.53, 17.17], BA: ['Bosnia and Herzegovina', 42.55, 45.28, 15.72, 19.63],
  BE: ['Belgium', 49.49, 51.56, 2.38, 6.41], BG: ['Bulgaria', 41.23, 44.22, 22.35, 28.89],
  CH: ['Switzerland', 45.81, 47.81, 5.95, 10.5], CY: ['Cyprus', 34.43, 35.92, 32.02, 34.86],
  CZ: ['Czechia', 48.55, 51.06, 12.09, 18.86], DE: ['Germany', 47.27, 55.1, 5.86, 15.05],
  DK: ['Denmark', 54.45, 57.96, 7.71, 15.56], EE: ['Estonia', 57.5, 59.94, 21.38, 28.21],
  ES: ['Spain', 27.43, 44.0, -18.4, 4.6], FI: ['Finland', 59.45, 70.1, 19.08, 31.59],
  FO: ['Faroe Islands', 61.13, 62.6, -8.12, -5.82], FR: ['France', 41.3, 51.12, -5.25, 9.6],
  GB: ['United Kingdom', 49.67, 61.07, -14.02, 2.1], GG: ['Guernsey', 49.21, 49.95, -3.03, -2.05],
  GI: ['Gibraltar', 36.05, 36.16, -5.4, -5.27], GR: ['Greece', 34.71, 41.75, 19.11, 29.69],
  HR: ['Croatia', 42.17, 46.56, 13.21, 19.45], HU: ['Hungary', 45.73, 48.59, 16.11, 22.9],
  IE: ['Ireland', 51.22, 55.64, -11.02, -5.65], IM: ['Isle of Man', 53.84, 54.56, -5.18, -3.96],
  IS: ['Iceland', 63.08, 67.36, -25.02, -12.8], IT: ['Italy', 35.28, 47.1, 6.62, 18.79],
  JE: ['Jersey', 48.87, 49.46, -2.57, -1.83], LI: ['Liechtenstein', 47.04, 47.28, 9.47, 9.64],
  LT: ['Lithuania', 53.89, 56.46, 20.65, 26.84], LU: ['Luxembourg', 49.44, 50.19, 5.73, 6.54],
  LV: ['Latvia', 55.67, 58.09, 20.6, 28.25], MC: ['Monaco', 43.51, 43.76, 7.4, 7.54],
  MD: ['Moldova', 45.46, 48.5, 26.61, 30.17], ME: ['Montenegro', 41.68, 43.56, 18.41, 20.36],
  MK: ['North Macedonia', 40.85, 42.38, 20.45, 23.04], MT: ['Malta', 35.58, 36.29, 13.93, 14.83],
  NL: ['Netherlands', 50.75, 53.75, 3.2, 7.23], NO: ['Norway', 57.9, 81.03, -9.69, 34.69],
  PL: ['Poland', 49.0, 55.04, 14.06, 24.15], PT: ['Portugal', 29.82, 42.16, -31.56, -6.18],
  RO: ['Romania', 43.61, 48.27, 20.26, 30.05], RS: ['Serbia', 42.23, 46.19, 18.81, 23.01],
  SE: ['Sweden', 55.13, 69.06, 10.59, 24.18], SI: ['Slovenia', 45.42, 46.88, 13.37, 16.6],
  SK: ['Slovakia', 47.73, 49.62, 16.83, 22.57], SM: ['San Marino', 43.89, 44.0, 12.4, 12.52],
  UA: ['Ukraine', 44.18, 52.38, 22.13, 40.23], VA: ['Vatican City', 41.9, 41.91, 12.44, 12.46],
  XK: ['Kosovo', 41.85, 43.28, 20.01, 21.79],
};
const MARGIN = 0.05;
const inCountry = (cc, lat, lon) => {
  const b = COUNTRIES[cc];
  return !!b && lat >= b[1] - MARGIN && lat <= b[2] + MARGIN && lon >= b[3] - MARGIN && lon <= b[4] + MARGIN;
};

// Queer community centres checked on their operators' websites (address facts only), for
// centres OpenStreetMap and Wikidata do not list (or list at an old address). Pins come from
// Nominatim for the published address. Keep this list short and reviewed.
const SUPPLEMENT = [
  {
    key: 'operator:sonntags-club.de',
    name: 'Sonntags-Club',
    street: 'Greifenhagener Straße', housenumber: '28', postcode: '10437', city: 'Berlin', country: 'DE',
    website: 'https://www.sonntags-club.de/',
    source: { name: 'Sonntags-Club', url: 'https://www.sonntags-club.de/info.php' },
  },
  {
    key: 'operator:lesbenberatung-berlin.de',
    name: 'Lesbenberatung Berlin',
    street: 'Kulmer Straße', housenumber: '20a', postcode: '10783', city: 'Berlin', country: 'DE',
    website: 'https://www.lesbenberatung-berlin.de/',
    source: { name: 'Lesbenberatung Berlin', url: 'https://www.lesbenberatung-berlin.de/impressum/' },
  },
  {
    key: 'operator:transinterqueer.org',
    name: 'TransInterQueer (TrIQ)',
    street: 'Gürtelstraße', housenumber: '35', postcode: '10247', city: 'Berlin', country: 'DE',
    website: 'https://www.transinterqueer.org/',
    source: { name: 'TransInterQueer e.V.', url: 'https://www.transinterqueer.org/' },
  },
  {
    // OpenStreetMap still shows the former rooms at Schillerpromenade 1 (excluded below).
    key: 'operator:rut-berlin.de',
    name: 'RuT – Rad und Tat',
    street: 'Berolinastraße', housenumber: '9A', postcode: '10178', city: 'Berlin', country: 'DE',
    website: 'https://www.rut-berlin.de/',
    source: { name: 'RuT – Rad und Tat e.V.', url: 'https://www.rut-berlin.de/' },
  },
].map((s) => ({ ...s, category: 'Queer centre' }));

// OpenStreetMap objects that match the tags but are not what the catalog lists.
const OSM_EXCLUDE = {
  'node/1791368627': 'outdated address; the operator lists new rooms (see SUPPLEMENT)',
  'way/1030332468': 'residential trailer site, not a centre',
  // General halls, youth centres and social centres tagged as LGBTQ-primary (checked by name
  // and tags on 5 Dec 2026).
  'way/82178243': 'general centre, not queer-specific',
  'way/178453049': 'general centre, not queer-specific',
  'node/13372495331': 'general centre, not queer-specific',
  'node/518335634': 'general centre, not queer-specific',
  'node/13112833101': 'general centre, not queer-specific',
  'way/188493925': 'general centre, not queer-specific',
  'way/204009916': 'general centre, not queer-specific',
  'way/905131303': 'general centre, not queer-specific',
  'way/78451733': 'general centre, not queer-specific',
  'way/461932012': 'general centre, not queer-specific',
  'way/957165302': 'general centre, not queer-specific',
  'way/734311745': 'general centre, not queer-specific',
  'node/7299794357': 'general centre, not queer-specific',
  'node/7430404991': 'general centre, not queer-specific',
  'way/595111365': 'general centre, not queer-specific',
  'node/8817535894': 'general centre, not queer-specific',
  'node/8353966567': 'general centre, not queer-specific',
  'node/11817955817': 'general centre, not queer-specific',
  'node/9626141508': 'general centre, not queer-specific',
  'node/9948108656': 'general centre, not queer-specific',
  'node/13404227561': 'library inside a listed centre',
  'node/7575867788': 'testing service, not a centre',
};
// Municipal and village halls that carry lgbtq=primary by mistake.
const GENERIC_HALL = /^(salles?|sall)\b|polyvalente|salle des f[eéê]tes|maison pour tous|maison des associations|foyer rural|village hall|community hub|foodbank|gemeindehaus|b[uü]rgerhaus|dorfgemeinschaftshaus/i;

// ---------------------------------------------------------------- helpers

const args = process.argv.slice(2);
const flag = (name) => args.includes(name);
const option = (name) => {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
};
const OFFLINE = flag('--offline');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const sha = (text) => createHash('sha256').update(text).digest();
const shortHash = (text) => sha(text).toString('hex').slice(0, 20);

export function stableId(key) {
  const b = Buffer.from(sha(key).subarray(0, 16));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const h = b.toString('hex');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}
const V4 = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

function cachePath(name) {
  return join(CACHE, name);
}
function readCache(name) {
  const p = cachePath(name);
  return existsSync(p) ? JSON.parse(readFileSync(p, 'utf8')) : undefined;
}
function writeCache(name, value) {
  const p = cachePath(name);
  mkdirSync(dirname(p), { recursive: true });
  writeFileSync(p, JSON.stringify(value));
}

async function fetchText(url, init = {}, timeoutMs = 60_000) {
  const res = await fetch(url, {
    ...init,
    headers: { 'User-Agent': UA, ...(init.headers ?? {}) },
    signal: AbortSignal.timeout(timeoutMs),
    redirect: 'follow',
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${res.status} ${url.slice(0, 120)}: ${text.slice(0, 200)}`);
  return text;
}

// POST without fetch's five-minute header timeout (Overpass answers only when done).
function postLong(url, form, timeoutMs) {
  return new Promise((ok, fail) => {
    const body = new URLSearchParams(form).toString();
    const req = request(url, { method: 'POST', headers: { 'User-Agent': UA, 'Content-Type': 'application/x-www-form-urlencoded', 'Content-Length': Buffer.byteLength(body) } }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf8');
        if (res.statusCode !== 200) fail(new Error(`${res.statusCode} ${url}: ${text.slice(0, 200)}`));
        else ok(text);
      });
      res.on('error', fail);
    });
    req.setTimeout(timeoutMs, () => req.destroy(new Error('timeout')));
    req.on('error', fail);
    req.end(body);
  });
}

// Main sources: fetched again when the cached copy is older than --max-age-hours (default 24);
// cache only with --offline.
const MAX_AGE_MS = Number(option('--max-age-hours') ?? 24) * 3600_000;
async function cachedSource(name, fetcher) {
  const p = cachePath(name);
  if (!OFFLINE && existsSync(p) && Date.now() - statSync(p).mtimeMs < MAX_AGE_MS) return readCache(name);
  if (OFFLINE) {
    const value = readCache(name);
    if (value === undefined) throw new Error(`--offline: no cached ${name}`);
    return value;
  }
  const value = await fetcher();
  writeCache(name, value);
  return value;
}

const fold = (s) => s.normalize('NFKD').replace(/[̀-ͯ]/g, '').toLowerCase();
const STOP = new Set(
  'e v ev e.v the der die das le la les el il de del des van von und and et y i of fur for gmbh ggmbh ug verein association asbl vzw zs club'.split(
    ' ',
  ),
);
export function nameTokens(name) {
  return fold(name)
    .replace(/&/g, ' and ')
    .replace(/[^a-z0-9]+/g, ' ')
    .split(' ')
    .filter((t) => t && !STOP.has(t));
}
export const compactName = (name) => nameTokens(name).join('');
function bigrams(s) {
  const out = [];
  for (let i = 0; i < s.length - 1; i++) out.push(s.slice(i, i + 2));
  return out;
}
function similarNames(a, b) {
  const ca = compactName(a);
  const cb = compactName(b);
  if (!ca || !cb) return false;
  if (ca === cb) return true;
  if (Math.min(ca.length, cb.length) >= 4 && (ca.includes(cb) || cb.includes(ca))) return true;
  const ta = new Set(nameTokens(a));
  const tb = new Set(nameTokens(b));
  const inter = [...ta].filter((t) => tb.has(t)).length;
  if (inter / new Set([...ta, ...tb]).size >= 0.5) return true;
  const ba = bigrams(ca);
  const bb = bigrams(cb);
  const pool = [...bb];
  let hits = 0;
  for (const g of ba) {
    const i = pool.indexOf(g);
    if (i >= 0) {
      hits++;
      pool.splice(i, 1);
    }
  }
  return (2 * hits) / (ba.length + bb.length || 1) >= 0.6;
}
function distanceM(a, b) {
  const R = 6371000;
  const toRad = (d) => (d * Math.PI) / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLon = toRad(b.lon - a.lon);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

// Hosts shared by many unrelated places: compare host plus the first path segments.
const SHARED_HOSTS = /(^|\.)(facebook\.com|instagram\.com|twitter\.com|x\.com|github\.com|gitlab\.com|meetup\.com|linktr\.ee|wordpress\.com|blogspot\.com|google\.com|sites\.google\.com|berlin\.de|fablabs\.io|wikipedia\.org|wiki\.hackerspaces\.org|t\.me|youtube\.com|mastodon\.social|chaos\.social|ccc\.de|lsvd\.de)$/;
export function websiteKey(url) {
  try {
    const u = new URL(url);
    const host = u.hostname.toLowerCase().replace(/^www\./, '');
    if (SHARED_HOSTS.test(host)) {
      const segs = u.pathname.split('/').filter(Boolean).slice(0, 2).join('/').toLowerCase();
      return segs ? `${host}/${segs}` : undefined;
    }
    return host;
  } catch {
    return undefined;
  }
}
function httpsUrl(url) {
  if (!url) return undefined;
  let u = String(url).trim().split(/[;\s]/)[0];
  if (!/^[a-z]+:\/\//i.test(u)) u = `https://${u}`;
  try {
    const parsed = new URL(u);
    if (parsed.protocol !== 'https:' || !parsed.hostname.includes('.') || parsed.username || parsed.password) return undefined;
    return parsed.toString();
  } catch {
    return undefined;
  }
}
const clean = (s) => (s == null ? undefined : String(s).replace(/[\u0000-\u001f\u007f-\u009f]+/g, ' ').replace(/\s+/g, ' ').trim() || undefined);
const clip = (s, n) => (s && s.length > n ? s.slice(0, n - 1).trimEnd() + '…' : s);

function formatAddress({ street, housenumber, postcode, city }) {
  const line1 = [street, housenumber].filter(Boolean).join(' ');
  const line2 = [postcode, city].filter(Boolean).join(' ');
  return [line1, line2].filter(Boolean).join(', ') || undefined;
}
const addressScore = (r) => (r.street ? 2 : 0) + (r.housenumber ? 1 : 0) + (r.postcode ? 1 : 0) + (r.city ? 1 : 0);

// ---------------------------------------------------------------- OpenStreetMap

const QUEER_FOR = /^(lgbt\w*|lgbitq\w*|queer|homosexual|gay|lesbian|bisexual|trans\w*)$/i;
const CENTRE_NAME = /zent|cent|haus|huis|house|casa|maison|treff|club|klub|centr|kentro|kozpont|k[oö]zpont|dom|hus|talo|lokal|space|cafe|caf[eé]|checkpoint|switchboard/i;

function osmCategory(tags) {
  const name = tags.name ?? '';
  const forValues = (tags['community_centre:for'] ?? '').split(/[;,]/).map((v) => v.trim()).filter(Boolean);
  const queerFor = forValues.filter((v) => QUEER_FOR.test(v)).length;
  const isQueer =
    (queerFor > 0 && forValues.length - queerFor <= 2) ||
    /lgbt|queer/i.test(tags.community_centre ?? '') ||
    (/^(primary|only)$/.test(tags.lgbtq ?? '') &&
      (/^(community_centre|social_centre)$/.test(tags.amenity ?? '') ||
        ((tags.amenity === 'social_facility' || tags.office) && CENTRE_NAME.test(name))));
  const isSpace =
    tags.leisure === 'hackerspace' ||
    /^(hackerspace|makerspace|fablab)$/.test(tags.club ?? '') ||
    tags.craft === 'makerspace' ||
    /^(makerspace|fablab|hackerspace)$/.test(tags.amenity ?? '');
  if (isSpace) {
    if (
      tags.hackerspace === 'fablab' ||
      tags.amenity === 'fablab' ||
      tags.club === 'fablab' ||
      tags.workshop === 'fablab' ||
      /^fab\s*-?\s*lab$/i.test(tags.network ?? '') ||
      /fab\s*-?\s*lab/i.test(name)
    )
      return 'Fab lab';
    if (/makerspace/.test(`${tags.hackerspace} ${tags.club} ${tags.craft} ${tags.amenity}`) || /maker/i.test(name)) return 'Makerspace';
    return 'Hackerspace';
  }
  if (isQueer) return 'Queer centre';
  return undefined;
}

// Tagged like a space or centre but something else: repair-café events, studios, kink venues.
function osmNotAListing(tags, category) {
  if (/repair\s*-?\s*caf/i.test(`${tags.name} ${tags.network} ${tags.workshop}`)) return 'OSM repair café';
  // Coworking offices, shops and IT businesses tagged as hackerspaces, without a workshop.
  const workshopHint = tags.workshop || tags.hackerspace || /fab|lab|hack|maker|atelier|werkstatt|workshop/i.test(tags.name ?? '');
  if (category !== 'Queer centre' && !workshopHint && (tags.amenity === 'coworking_space' || tags.office === 'coworking' || tags.office === 'it' || tags.shop))
    return 'OSM coworking or shop';
  if (tags.amenity === 'studio') return 'OSM studio';
  if (category === 'Queer centre' && GENERIC_HALL.test(tags.name ?? '')) return 'OSM general hall tagged LGBTQ';
  if (category === 'Queer centre' && (tags.kinky || tags.bdsm || Object.keys(tags).some((k) => k.startsWith('fetish')))) return 'OSM kink venue';
  return undefined;
}

function pastDate(value) {
  const m = /^(\d{4})(?:-(\d{2}))?(?:-(\d{2}))?/.exec(value ?? '');
  if (!m) return false;
  return `${m[1]}-${m[2] ?? '01'}-${m[3] ?? '01'}` <= TODAY;
}
function futureDate(value) {
  const m = /^(\d{4})(?:-(\d{2}))?(?:-(\d{2}))?/.exec(value ?? '');
  return !!m && `${m[1]}-${m[2] ?? '12'}-${m[3] ?? '31'}` > TODAY;
}
function osmClosedReason(tags) {
  if (pastDate(tags.end_date)) return 'OSM end_date';
  if (futureDate(tags.opening_date) || futureDate(tags.start_date)) return 'OSM planned';
  for (const k of ['disused', 'abandoned', 'closed', 'demolished', 'construction', 'proposed']) {
    if (tags[k] && tags[k] !== 'no') return `OSM ${k}`;
  }
  if (tags.opening_hours === 'closed' || tags.opening_hours === 'off') return 'OSM opening_hours closed';
  if (/\b(closed|geschlossen|aufgel[oö]st|defunct|ehemalig\w*|former|fermé|chiuso|cerrado|gesloten)\b/i.test(tags.name ?? '')) return 'OSM name says closed';
  return undefined;
}

// A few Europe-wide queries, one per tag filter: candidates by tag, then each country's
// boundary filters that small set, so every element follows the area that contains it.
const EUROPE_BBOX = '27,-32,81.5,45';
const OSM_FILTERS = [
  '["leisure"="hackerspace"]',
  '["club"~"^(hackerspace|makerspace|fablab)$"]',
  '["craft"="makerspace"]',
  '["amenity"~"^(makerspace|fablab|hackerspace)$"]',
  '["community_centre:for"~"lgbt|lgbitq|queer|homosexual",i]',
  '["community_centre"~"lgbt|queer",i]',
  '["lgbtq"~"^(primary|only)$"]["amenity"~"^(community_centre|social_centre|social_facility)$"]',
  '["lgbtq"="primary"]["office"]',
  '["lgbtq"="only"]["office"]',
];
function overpassQuery(filter, timeout) {
  return `[out:json][timeout:${timeout}];
nwr${filter}(${EUROPE_BBOX})->.cands;
area["ISO3166-1:alpha2"~"^(${Object.keys(COUNTRIES).join('|')})$"]["admin_level"="2"]->.countries;
foreach.countries->.c(
  .c out tags;
  nwr.cands(area.c);
  out center tags;
);`;
}

// Public Overpass instances, tried in turn when one is at capacity.
const OVERPASS = [
  'https://overpass-api.de/api/interpreter',
];

async function overpass(filter, index) {
  return cachedSource(`overpass-${index}.json`, async () => {
    for (let attempt = 0; ; attempt++) {
      const endpoint = OVERPASS[attempt % OVERPASS.length];
      try {
        const text = await postLong(endpoint, { data: overpassQuery(filter, 240) }, 300_000);
        const json = JSON.parse(text);
        if (json.remark) throw new Error(json.remark);
        const found = new Set(json.elements.filter((e) => e.type === 'area').map((e) => e.tags['ISO3166-1:alpha2']));
        const missing = Object.keys(COUNTRIES).filter((c) => !found.has(c));
        if (missing.length) throw new Error(`country areas missing: ${missing.join(',')}`);
        await sleep(5000);
        return json;
      } catch (e) {
        if (attempt >= 9) throw e;
        console.error(`overpass ${index} (${endpoint}): ${e.message.split('\n')[0].slice(0, 100)}; retry`);
        await sleep(20_000 * (attempt + 1));
      }
    }
  });
}

async function loadOsm(countries, stats) {
  const records = [];
  const data = { elements: [] };
  for (const [i, filter] of OSM_FILTERS.entries()) data.elements.push(...(await overpass(filter, i)).elements);
  const seen = new Set();
  let cc;
  {
    for (const el of data.elements ?? []) {
      if (el.type === 'area') {
        cc = el.tags['ISO3166-1:alpha2'];
        continue;
      }
      // Border objects can sit in two boundaries; the first country whose box holds the pin wins.
      if (!countries.includes(cc) || seen.has(`${el.type}/${el.id}`)) continue;
      const tags = el.tags ?? {};
      const lat = el.lat ?? el.center?.lat;
      const lon = el.lon ?? el.center?.lon;
      const name = clean(tags.name ?? tags.official_name ?? tags['name:en']);
      const category = osmCategory(tags);
      if (!category || !name || lat == null) continue;
      if (!inCountry(cc, lat, lon)) continue; // overseas parts of a country
      seen.add(`${el.type}/${el.id}`);
      const excluded = OSM_EXCLUDE[`${el.type}/${el.id}`] ? 'OSM reviewed exclusion' : osmNotAListing(tags, category);
      if (excluded) {
        stats.dropped[excluded] = (stats.dropped[excluded] ?? 0) + 1;
        continue;
      }
      const closed = osmClosedReason(tags);
      if (closed) {
        stats.dropped[closed] = (stats.dropped[closed] ?? 0) + 1;
        continue;
      }
      const url = `https://www.openstreetmap.org/${el.type}/${el.id}`;
      records.push({
        kind: 'osm',
        key: `osm:${el.type}/${el.id}`,
        osm: `${el.type}/${el.id}`,
        wikidata: /^Q\d+$/.test(tags.wikidata ?? '') ? tags.wikidata : undefined,
        name,
        category,
        lat,
        lon,
        country: cc,
        street: clean(tags['addr:street'] ?? tags['addr:place']),
        housenumber: clean(tags['addr:housenumber']),
        postcode: clean(tags['addr:postcode']),
        city: clean(tags['addr:city']),
        website: tags.website ?? tags['contact:website'] ?? tags.url,
        source: { name: OSM.name, url, licence: OSM.licence },
      });
    }
  }
  return records;
}

// ---------------------------------------------------------------- Wikidata

const WD_CLASSES = {
  Q1032372: 'Hackerspace',
  Q45820240: 'Makerspace',
  Q19893104: 'Makerspace',
  Q1390062: 'Fab lab',
  Q2945640: 'Queer centre',
};
const WD_PRIORITY = ['Queer centre', 'Fab lab', 'Makerspace', 'Hackerspace'];

async function loadWikidata(countries, stats) {
  const query = `SELECT ?item ?cls ?label ?coord ?website ?iso ?osmrel ?osmnode ?osmway ?dissolved ?end ?closure ?stateLabel ?street ?postcode WHERE {
  VALUES ?cls { ${Object.keys(WD_CLASSES).map((q) => `wd:${q}`).join(' ')} }
  ?item wdt:P31 ?cls .
  OPTIONAL { ?item wdt:P625 ?coord }
  OPTIONAL { ?item wdt:P856 ?website }
  OPTIONAL { ?item wdt:P17 ?country . ?country wdt:P297 ?iso }
  OPTIONAL { ?item wdt:P402 ?osmrel }
  OPTIONAL { ?item wdt:P11693 ?osmnode }
  OPTIONAL { ?item wdt:P10689 ?osmway }
  OPTIONAL { ?item wdt:P576 ?dissolved }
  OPTIONAL { ?item wdt:P582 ?end }
  OPTIONAL { ?item wdt:P3999 ?closure }
  OPTIONAL { ?item wdt:P5817 ?state . ?state rdfs:label ?stateLabel . FILTER(LANG(?stateLabel) = "en") }
  OPTIONAL { ?item wdt:P6375 ?street }
  OPTIONAL { ?item wdt:P281 ?postcode }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "mul,en,de,fr,nl,it,es,pt,pl,cs,sk,sl,hr,sv,da,nb,fi,et,lv,lt,hu,ro,bg,el,uk,ca,eu,gl,ga,cy,is" . ?item rdfs:label ?label }
}`;
  const data = await cachedSource('wikidata.json', async () => {
    for (let attempt = 0; ; attempt++) {
      try {
        return JSON.parse(
          await fetchText(
            `https://query.wikidata.org/sparql?query=${encodeURIComponent(query)}`,
            { headers: { Accept: 'application/sparql-results+json' } },
            120_000,
          ),
        );
      } catch (e) {
        if (attempt >= 4) throw e;
        console.error(`wikidata: ${e.message.slice(0, 80)}; retry`);
        await sleep(60_000 * (attempt + 1));
      }
    }
  });
  const items = new Map();
  for (const b of data.results.bindings) {
    const qid = b.item.value.split('/').pop();
    const it = items.get(qid) ?? { qid, classes: new Set(), labels: {}, websites: new Set(), isos: new Set(), osm: new Set() };
    it.classes.add(WD_CLASSES[b.cls.value.split('/').pop()]);
    if (b.label && !/^Q\d+$/.test(b.label.value)) it.label = b.label.value;
    if (b.coord && !it.coord) {
      const m = /Point\(([-\d.eE]+) ([-\d.eE]+)\)/.exec(b.coord.value);
      if (m) it.coord = { lon: +m[1], lat: +m[2] };
    }
    if (b.website) it.websites.add(b.website.value);
    if (b.iso) it.isos.add(b.iso.value);
    if (b.osmrel) it.osm.add(`relation/${b.osmrel.value}`);
    if (b.osmnode) it.osm.add(`node/${b.osmnode.value}`);
    if (b.osmway) it.osm.add(`way/${b.osmway.value}`);
    for (const k of ['dissolved', 'end', 'closure']) if (b[k]) it.closed = `Wikidata ${k}`;
    if (b.stateLabel && /closed|defunct|demolish|abandon|ruin|destroyed|former|disused/i.test(b.stateLabel.value)) it.closed = 'Wikidata state of use';
    if (b.street) it.street = b.street.value;
    if (b.postcode) it.postcode = b.postcode.value;
    items.set(qid, it);
  }
  const records = [];
  for (const it of items.values()) {
    if (it.closed) {
      stats.dropped[it.closed] = (stats.dropped[it.closed] ?? 0) + 1;
      continue;
    }
    const iso = [...it.isos].find((c) => COUNTRIES[c]);
    if (it.isos.size && !iso) continue; // outside the covered countries
    if (!it.coord) {
      stats.dropped['Wikidata without coordinates'] = (stats.dropped['Wikidata without coordinates'] ?? 0) + 1;
      continue;
    }
    const country = iso && inCountry(iso, it.coord.lat, it.coord.lon) ? iso : undefined;
    if (!country && !Object.keys(COUNTRIES).some((c) => inCountry(c, it.coord.lat, it.coord.lon))) continue;
    if (country && !countries.includes(country)) continue;
    const name = clean(it.label);
    if (!name) continue;
    const category = WD_PRIORITY.find((c) => it.classes.has(c));
    records.push({
      kind: 'wikidata',
      key: `wikidata:${it.qid}`,
      wikidata: it.qid,
      osmLinks: [...it.osm],
      name,
      category,
      lat: it.coord.lat,
      lon: it.coord.lon,
      country,
      street: clean(it.street),
      postcode: clean(it.postcode),
      website: [...it.websites].sort()[0],
      source: { name: WIKIDATA.name, url: `https://www.wikidata.org/wiki/${it.qid}`, licence: WIKIDATA.licence },
    });
  }
  return records;
}

// ---------------------------------------------------------------- SpaceAPI

async function loadSpaceApi(stats) {
  const directory = await cachedSource('spaceapi-directory.json', async () =>
    JSON.parse(await fetchText('https://raw.githubusercontent.com/SpaceApi/directory/master/directory.json')),
  );
  const entries = Object.entries(directory);
  const results = new Array(entries.length);
  let next = 0;
  async function worker() {
    while (next < entries.length) {
      const i = next++;
      const [, endpoint] = entries[i];
      const name = `spaceapi/${shortHash(endpoint)}.json`;
      if (OFFLINE) {
        results[i] = readCache(name) ?? { endpoint, error: 'not cached' };
        continue;
      }
      try {
        results[i] = { endpoint, body: JSON.parse(await fetchText(endpoint, { headers: { Accept: 'application/json' } }, 15_000)) };
      } catch (e) {
        results[i] = { endpoint, error: String(e.message).slice(0, 200) };
      }
      writeCache(name, results[i]);
    }
  }
  await Promise.all(Array.from({ length: 8 }, worker));
  const records = [];
  for (const [i, [dirName, endpoint]] of entries.entries()) {
    const r = results[i];
    if (!r?.body) {
      stats.spaceapiUnreachable++;
      continue;
    }
    const b = r.body;
    const lat = Number(b.location?.lat);
    const lon = Number(b.location?.lon);
    if (!Number.isFinite(lat) || !Number.isFinite(lon) || (lat === 0 && lon === 0)) continue;
    if (!Object.keys(COUNTRIES).some((c) => inCountry(c, lat, lon))) continue;
    const cc = String(b.location?.country_code ?? '').toUpperCase();
    const website = b.url;
    const sourceUrl = httpsUrl(endpoint) ?? httpsUrl(website) ?? 'https://github.com/SpaceApi/directory';
    records.push({
      kind: 'spaceapi',
      key: `spaceapi:${endpoint}`,
      name: clean(b.space ?? dirName),
      category: /fab\s*-?\s*lab/i.test(b.space ?? dirName) ? 'Fab lab' : /maker/i.test(b.space ?? dirName) ? 'Makerspace' : 'Hackerspace',
      lat,
      lon,
      country: COUNTRIES[cc] && inCountry(cc, lat, lon) ? cc : undefined,
      rawAddress: clean(b.location?.address),
      website,
      source: { name: SPACEAPI.name, url: sourceUrl, licence: SPACEAPI.licence },
    });
  }
  return records;
}

// ---------------------------------------------------------------- hackerspaces.org (closed/planned only)

async function loadHackerspacesWiki() {
  return cachedSource('hackerspaces-wiki.json', async () => {
    const all = [];
    for (let offset = 0; offset < 20000; ) {
      const q = `[[Category:Hackerspace]][[Hackerspace status::closed||planned||suspended]]|?Location|?Website|?Hackerspace status|limit=500|offset=${offset}`;
      const j = JSON.parse(
        await fetchText(`https://wiki.hackerspaces.org/w/api.php?action=ask&format=json&query=${encodeURIComponent(q)}`),
      );
      for (const [title, v] of Object.entries(j.query?.results ?? {})) {
        const loc = v.printouts.Location?.[0];
        all.push({
          title,
          status: v.printouts['Hackerspace status']?.[0],
          lat: loc?.lat,
          lon: loc?.lon,
          website: v.printouts.Website?.[0],
        });
      }
      if (j['query-continue-offset'] == null) break;
      offset = j['query-continue-offset'];
      await sleep(1500);
    }
    return all;
  });
}

// ---------------------------------------------------------------- Nominatim (gaps only)

let lastNominatim = 0;
async function nominatim(path) {
  const name = `nominatim/${shortHash(path)}.json`;
  const hit = readCache(name);
  if (hit !== undefined) return hit;
  if (OFFLINE) return undefined;
  const wait = lastNominatim + 1100 - Date.now();
  if (wait > 0) await sleep(wait);
  lastNominatim = Date.now();
  try {
    const value = JSON.parse(await fetchText(`https://nominatim.openstreetmap.org/${path}`, {}, 30_000));
    writeCache(name, value);
    return value;
  } catch (e) {
    console.error(`nominatim: ${e.message.slice(0, 120)}`);
    return undefined;
  }
}
function nominatimSource(j) {
  return j?.osm_type && j?.osm_id
    ? { name: OSM.name, url: `https://www.openstreetmap.org/${j.osm_type}/${j.osm_id}`, licence: OSM.licence }
    : undefined;
}
// Pin for a published street address (supplement entries only).
async function geocode(s) {
  const q = new URLSearchParams({ format: 'jsonv2', limit: '1', street: `${s.housenumber} ${s.street}`, postalcode: s.postcode, city: s.city, countrycodes: s.country.toLowerCase() });
  const j = await nominatim(`search?${q}`);
  const hit = Array.isArray(j) ? j[0] : undefined;
  return hit ? { lat: +hit.lat, lon: +hit.lon, source: nominatimSource(hit) } : undefined;
}
async function reverse(lat, lon) {
  const j = await nominatim(`reverse?format=jsonv2&addressdetails=1&layer=address&zoom=18&lat=${lat.toFixed(6)}&lon=${lon.toFixed(6)}`);
  const a = j?.address;
  if (!a) return undefined;
  return {
    source: nominatimSource(j),
    country: String(a.country_code ?? '').toUpperCase(),
    city: a.city ?? a.town ?? a.village ?? a.municipality ?? a.hamlet ?? a.county,
    street: a.road ?? a.pedestrian ?? a.footway ?? a.square,
    housenumber: a.house_number,
    postcode: a.postcode,
  };
}

// ---------------------------------------------------------------- merge

class UnionFind {
  constructor(n) {
    this.p = Array.from({ length: n }, (_, i) => i);
  }
  find(i) {
    while (this.p[i] !== i) i = this.p[i] = this.p[this.p[i]];
    return i;
  }
  union(a, b) {
    this.p[this.find(a)] = this.find(b);
  }
}

const KIND_RANK = { existing: 0, supplement: 1, osm: 2, spaceapi: 3, wikidata: 4 };

function cluster(records) {
  const uf = new UnionFind(records.length);
  const byLink = new Map();
  const link = (k, i) => {
    if (!k) return;
    if (byLink.has(k)) uf.union(i, byLink.get(k));
    else byLink.set(k, i);
  };
  records.forEach((r, i) => {
    link(r.wikidata && `wd:${r.wikidata}`, i);
    link(r.osm && `osm:${r.osm}`, i);
    for (const o of r.osmLinks ?? []) link(`osm:${o}`, i);
  });
  // Spatial grid for the 200 m name rule and the website rule (same host within 3 km).
  const cell = (lat, lon) => `${Math.floor(lat * 20)}:${Math.floor(lon * 20)}`;
  const grid = new Map();
  records.forEach((r, i) => {
    const k = cell(r.lat, r.lon);
    if (!grid.has(k)) grid.set(k, []);
    grid.get(k).push(i);
  });
  records.forEach((r, i) => {
    r.webKey = r.website ? websiteKey(r.website) : undefined;
    const [cy, cx] = [Math.floor(r.lat * 20), Math.floor(r.lon * 20)];
    for (let dy = -1; dy <= 1; dy++)
      for (let dx = -1; dx <= 1; dx++)
        for (const j of grid.get(`${cy + dy}:${cx + dx}`) ?? []) {
          if (j <= i) continue;
          const o = records[j];
          const d = distanceM(r, o);
          const sameWeb = r.webKey && o.webKey && r.webKey === (o.webKey ?? websiteKey(o.website ?? ''));
          if ((d <= 200 && similarNames(r.name, o.name)) || (sameWeb && d <= 3000) || (r.kind === 'existing' && d <= 300 && similarNames(r.name, o.name))) {
            uf.union(i, j);
          }
        }
  });
  const groups = new Map();
  records.forEach((r, i) => {
    const root = uf.find(i);
    if (!groups.has(root)) groups.set(root, []);
    groups.get(root).push(r);
  });
  return [...groups.values()];
}

function idKey(group) {
  const existing = group.find((r) => r.kind === 'existing');
  if (existing) return { id: existing.id };
  // OpenStreetMap first: nearly every place has an OSM object, and gaining a Wikidata link later
  // (common) must not change the id (saves follow the id).
  const osm = [...new Set(group.flatMap((r) => [r.osm, ...(r.osmLinks ?? [])]).filter(Boolean))].sort();
  if (osm.length) return { key: `osm:${osm[0]}` };
  const qids = [...new Set(group.map((r) => r.wikidata).filter(Boolean))].sort((a, b) => +a.slice(1) - +b.slice(1));
  if (qids.length) return { key: `wikidata:${qids[0]}` };
  const sa = group.filter((r) => r.kind === 'spaceapi').map((r) => r.key).sort();
  if (sa.length) return { key: sa[0] };
  const web = group.map((r) => r.webKey).filter(Boolean).sort();
  if (web.length) return { key: `website:${web[0]}` };
  return { key: `name:${group[0].country}:${compactName(group[0].name)}` };
}

// ---------------------------------------------------------------- build

async function build() {
  const out = option('--out');
  if (!out) throw new Error('--out <file> is required');
  const countries = (option('--countries') ?? Object.keys(COUNTRIES).join(',')).split(',').map((c) => c.trim().toUpperCase());
  for (const c of countries) if (!COUNTRIES[c]) throw new Error(`unknown country ${c}`);
  const stats = { dropped: {}, spaceapiUnreachable: 0 };

  const existingData = JSON.parse(readFileSync(EXISTING, 'utf8'));
  const existing = existingData.spaces.map((s) => ({
    kind: 'existing',
    id: s.id,
    original: s,
    name: s.title,
    category: s.category,
    lat: s.lat_e6 / 1e6,
    lon: s.lon_e6 / 1e6,
    country: 'DE',
    city: s.city,
    source: { name: s.source.name, url: s.source.url, licence: OPERATOR_LICENCE },
  }));
  const supplement = [];
  for (const s of SUPPLEMENT.filter((x) => countries.includes(x.country))) {
    const pin = await geocode(s);
    if (!pin) {
      console.error(`supplement: no pin for ${s.name} (offline without cache?)`);
      continue;
    }
    supplement.push({ kind: 'supplement', ...s, lat: pin.lat, lon: pin.lon, pinSource: pin.source, source: { ...s.source, licence: OPERATOR_LICENCE } });
  }

  console.error('OpenStreetMap…');
  const osm = await loadOsm(countries, stats);
  console.error('Wikidata…');
  const wd = await loadWikidata(countries, stats);
  console.error('SpaceAPI…');
  const sa = await loadSpaceApi(stats);
  console.error('hackerspaces.org (closed/planned only)…');
  const hsClosed = await loadHackerspacesWiki();

  const records = [...existing, ...supplement, ...osm, ...wd, ...sa];
  const groups = cluster(records);

  const spaces = [];
  const unresolved = [];
  for (const group of groups) {
    group.sort((a, b) => KIND_RANK[a.kind] - KIND_RANK[b.kind] || (a.key ?? '').localeCompare(b.key ?? ''));
    const primary = group[0];
    const hasExisting = primary.kind === 'existing';
    // Any source saying closed/planned removes the place (not for hand-checked listings).
    if (!hasExisting) {
      const hit = hsClosed.find(
        (h) =>
          (h.lat != null && group.some((r) => distanceM(r, h) <= 200 && similarNames(r.name, h.title))) ||
          (h.website && group.some((r) => r.webKey && r.webKey === websiteKey(h.website) && similarNames(r.name, h.title))),
      );
      if (hit) {
        const reason = `hackerspaces.org ${hit.status}`;
        stats.dropped[reason] = (stats.dropped[reason] ?? 0) + 1;
        continue;
      }
    }
    let country = hasExisting ? 'DE' : group.find((r) => r.kind === 'osm')?.country ?? group.find((r) => r.country)?.country;
    const best = [...group].sort((a, b) => addressScore(b) - addressScore(a) || KIND_RANK[a.kind] - KIND_RANK[b.kind])[0];
    let parts = { street: best.street, housenumber: best.housenumber, postcode: best.postcode, city: group.find((r) => r.city)?.city };
    const extraSources = group.map((r) => r.pinSource).filter(Boolean);
    const candidates = country ? [country] : Object.keys(COUNTRIES).filter((c) => inCountry(c, primary.lat, primary.lon));
    if (!candidates.some((c) => countries.includes(c))) continue;
    if (!hasExisting && (!country || !parts.city || !parts.street)) {
      const rev = await reverse(primary.lat, primary.lon);
      if (rev) {
        let used = false;
        if (!country && COUNTRIES[rev.country]) [country, used] = [rev.country, true];
        if (!parts.city && rev.city) [parts.city, used] = [rev.city, true];
        // A street without a house number would only be the nearest road: keep the city then.
        if (!parts.street && rev.street && rev.housenumber) {
          parts = { ...parts, street: rev.street, housenumber: rev.housenumber, postcode: parts.postcode ?? rev.postcode };
          used = true;
        } else if (!parts.postcode && rev.postcode && !parts.street) parts.postcode = rev.postcode;
        if (used && rev.source) extraSources.push(rev.source);
      }
    }
    if (!country || !COUNTRIES[country] || !countries.includes(country) || !inCountry(country, primary.lat, primary.lon)) {
      if (!country) unresolved.push(`${primary.name} (${primary.kind}, no country)`);
      continue;
    }
    if (!parts.city) {
      unresolved.push(`${primary.name} (${country}, no city)`);
      continue;
    }
    const { id, key } = idKey(group);
    const seen = new Set();
    const sources = [];
    for (const src of [...group.map((r) => r.source), ...extraSources]) {
      if (!src?.url || seen.has(src.url)) continue;
      seen.add(src.url);
      sources.push({ name: src.name, url: src.url, licence: src.licence });
    }
    const website = group.map((r) => httpsUrl(r.website)).find(Boolean);
    let space;
    if (hasExisting) {
      const o = primary.original;
      space = {
        id: o.id,
        source: { name: o.source.name, url: o.source.url },
        licence: OPERATOR_LICENCE,
        sources,
        ...(website ? { website } : {}),
        title: o.title,
        category: o.category,
        description: o.description,
        address: o.address,
        city: o.city,
        country: 'DE',
        lat_e6: o.lat_e6,
        lon_e6: o.lon_e6,
      };
    } else {
      const city = clip(clean(parts.city), 120);
      let category = primary.category;
      if (category !== 'Queer centre' && /fab\s*-?\s*lab/i.test(primary.name)) category = 'Fab lab';
      const address = formatAddress({ ...parts, city }) ?? city;
      space = {
        id: stableId(key),
        source: { name: primary.source.name, url: primary.source.url },
        licence: primary.source.licence,
        sources,
        ...(website ? { website } : {}),
        title: clip(primary.name, 200),
        category,
        description: `${DESCRIPTION[category]} in ${city}.`,
        address: clip(address.includes(city) ? address : `${address}, ${city}`, 300),
        city,
        country,
        lat_e6: Math.round(primary.lat * 1e6),
        lon_e6: Math.round(primary.lon * 1e6),
      };
    }
    spaces.push(space);
  }

  // A merged cluster can still sit next to an identically named one (two clusters joined
  // only through a chain); keep the one with more sources.
  spaces.sort((a, b) => b.sources.length - a.sources.length);
  const kept = [];
  for (const s of spaces) {
    const dup = kept.find((k) => compactName(k.title) === compactName(s.title) && distanceM(toPoint(k), toPoint(s)) <= 200);
    if (dup) {
      for (const src of s.sources) if (!dup.sources.some((x) => x.url === src.url)) dup.sources.push(src);
      stats.dropped['duplicate after merge'] = (stats.dropped['duplicate after merge'] ?? 0) + 1;
      continue;
    }
    kept.push(s);
  }
  const ids = new Set();
  for (const s of kept) {
    if (ids.has(s.id)) throw new Error(`id collision ${s.id} ${s.title}`);
    ids.add(s.id);
  }
  kept.sort(
    (a, b) =>
      a.country.localeCompare(b.country) ||
      a.city.localeCompare(b.city, 'en') ||
      a.title.localeCompare(b.title, 'en') ||
      a.id.localeCompare(b.id),
  );
  const outPath = resolve(ROOT, out);
  mkdirSync(dirname(outPath), { recursive: true });
  writeFileSync(outPath, JSON.stringify({ complete_spaces: true, spaces: kept, events: [] }, null, 2) + '\n');

  console.log(`raw records: existing ${existing.length}, supplement ${supplement.length}, OpenStreetMap ${osm.length}, Wikidata ${wd.length}, SpaceAPI ${sa.length} (${stats.spaceapiUnreachable} endpoints unreachable), hackerspaces.org closed/planned ${hsClosed.length}`);
  console.log('dropped:', JSON.stringify(stats.dropped));
  if (unresolved.length) console.log(`unresolved (${unresolved.length}):`, unresolved.slice(0, 30).join('; '));
  const problems = validate({ spaces: kept, events: [] });
  report(kept);
  if (problems.length) {
    console.error(problems.join('\n'));
    process.exit(1);
  }
  console.log(`wrote ${kept.length} spaces to ${out}`);
}

const toPoint = (s) => ({ lat: s.lat_e6 / 1e6, lon: s.lon_e6 / 1e6 });

// ---------------------------------------------------------------- validation

const bounded = (text, max) => typeof text === 'string' && text.trim() !== '' && [...text].length <= max && !/[\u0000-\u001f\u007f-\u009f]/.test(text);
const isHttps = (u) => {
  try {
    const p = new URL(u);
    return p.protocol === 'https:' && !!p.hostname && !p.username && !p.password;
  } catch {
    return false;
  }
};
const SPACE_KEYS = new Set(['id', 'source', 'licence', 'sources', 'website', 'title', 'category', 'description', 'address', 'city', 'country', 'lat_e6', 'lon_e6']);

function validate(manifest) {
  const problems = [];
  if (!Array.isArray(manifest.spaces) || !Array.isArray(manifest.events)) return ['manifest needs spaces[] and events[]'];
  const ids = new Set();
  for (const s of manifest.spaces) {
    const label = `${s.id} ${s.title}`;
    for (const k of Object.keys(s)) if (!SPACE_KEYS.has(k)) problems.push(`${label}: unknown field ${k}`);
    if (!V4.test(s.id ?? '')) problems.push(`${label}: id is not a v4 UUID`);
    if (ids.has(s.id)) problems.push(`${label}: duplicate id`);
    ids.add(s.id);
    if (!s.source || !bounded(s.source.name, 120) || !isHttps(s.source.url)) problems.push(`${label}: bad source`);
    if (!bounded(s.licence, 120)) problems.push(`${label}: missing licence`);
    if (!Array.isArray(s.sources) || !s.sources.length) problems.push(`${label}: empty sources`);
    else {
      if (!s.sources.some((x) => x.url === s.source?.url && x.name === s.source?.name && x.licence === s.licence)) problems.push(`${label}: sources lack the primary source`);
      for (const x of s.sources) if (!bounded(x.name, 120) || !isHttps(x.url) || !bounded(x.licence, 120)) problems.push(`${label}: bad entry in sources`);
    }
    if (s.website !== undefined && !isHttps(s.website)) problems.push(`${label}: website not https`);
    if (!bounded(s.title, 200)) problems.push(`${label}: title`);
    if (!CATEGORIES.includes(s.category)) problems.push(`${label}: category ${s.category}`);
    if (!bounded(s.description, 4000)) problems.push(`${label}: description`);
    if (!bounded(s.address, 300)) problems.push(`${label}: address`);
    if (!bounded(s.city, 120)) problems.push(`${label}: city`);
    if (!Number.isInteger(s.lat_e6) || !Number.isInteger(s.lon_e6)) problems.push(`${label}: coordinates`);
    else if (!COUNTRIES[s.country]) problems.push(`${label}: country ${s.country} not covered`);
    else if (!inCountry(s.country, s.lat_e6 / 1e6, s.lon_e6 / 1e6)) problems.push(`${label}: coordinates outside ${s.country}`);
  }
  const existing = JSON.parse(readFileSync(EXISTING, 'utf8')).spaces;
  for (const e of existing) if (!ids.has(e.id)) problems.push(`hand-checked space missing: ${e.id} ${e.title}`);
  // Same normalised name within 200 m.
  const byName = new Map();
  for (const s of manifest.spaces) {
    const k = compactName(s.title ?? '');
    if (!byName.has(k)) byName.set(k, []);
    byName.get(k).push(s);
  }
  for (const list of byName.values())
    for (let i = 0; i < list.length; i++)
      for (let j = i + 1; j < list.length; j++)
        if (distanceM(toPoint(list[i]), toPoint(list[j])) <= 200) problems.push(`duplicate: ${list[i].title} / ${list[j].title} (${list[i].id}, ${list[j].id})`);
  return problems;
}

function report(spaces) {
  const by = (f) => spaces.reduce((m, s) => ((m[f(s)] = (m[f(s)] ?? 0) + 1), m), {});
  const table = {};
  for (const s of spaces) {
    table[s.country] ??= Object.fromEntries(CATEGORIES.map((c) => [c, 0]));
    table[s.country][s.category]++;
  }
  console.log(`total ${spaces.length}`);
  console.log('per category:', JSON.stringify(by((s) => s.category)));
  console.log('primary source:', JSON.stringify(by((s) => s.source.name.match(/^(OpenStreetMap|Wikidata|SpaceAPI)$/) ? s.source.name : 'Operator website')));
  const contrib = {};
  for (const s of spaces) for (const n of new Set(s.sources.map((x) => (/^(OpenStreetMap|Wikidata|SpaceAPI)$/.test(x.name) ? x.name : 'Operator website')))) contrib[n] = (contrib[n] ?? 0) + 1;
  console.log('listings per contributing source:', JSON.stringify(contrib));
  console.log('Berlin:', JSON.stringify(by((s) => (s.country === 'DE' && s.city === 'Berlin' ? s.category : '-'))));
  console.log('country  Hackerspace Makerspace FabLab Queer Total');
  for (const [cc, row] of Object.entries(table).sort()) {
    const total = Object.values(row).reduce((a, b) => a + b, 0);
    console.log(`${cc.padEnd(8)} ${String(row.Hackerspace).padStart(11)} ${String(row.Makerspace).padStart(10)} ${String(row['Fab lab']).padStart(6)} ${String(row['Queer centre']).padStart(5)} ${String(total).padStart(5)}`);
  }
}

function check(file) {
  const manifest = JSON.parse(readFileSync(resolve(ROOT, file), 'utf8'));
  const problems = validate(manifest);
  report(manifest.spaces ?? []);
  if (problems.length) {
    console.error(`${problems.length} problem(s):\n${problems.join('\n')}`);
    process.exit(1);
  }
  console.log('check passed');
}

if (fileURLToPath(import.meta.url) === resolve(process.argv[1] ?? "")) {
  const target = option('--check');
  (target ? Promise.resolve(check(target)) : build()).catch((e) => {
    console.error(e.stack ?? e);
    process.exit(1);
  });
}
