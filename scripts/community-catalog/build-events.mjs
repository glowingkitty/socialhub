#!/usr/bin/env node
// Build catalog/community-events-upcoming.json from public calendars that community spaces
// publish themselves (hackerspaces, makerspaces, fab labs).
//
// Usage (Node 24, no npm dependencies):
//   node scripts/community-catalog/build-events.mjs             fetch feeds, write the manifest
//   node scripts/community-catalog/build-events.mjs --offline   re-use the cached raw feeds
//   node scripts/community-catalog/build-events.mjs --check catalog/community-events-upcoming.json
//   Options: --until YYYY-MM-DD (last day, default 2027-02-28), --from YYYY-MM-DD (default today),
//            --out FILE (default catalog/community-events-upcoming.json)
//
// Raw feeds are cached in .local/community-catalog/sources/events/ (gitignored).
// Import: scripts/staging.sh CONFIG catalog-import < catalog/community-events-upcoming.json
//
// Sources: the FEEDS list below. Each is an iCalendar feed linked by the space itself (its SpaceAPI
// `feeds.calendar` entry or its own website). Terms, imprints and robots.txt were checked on
// 2026-12-05; none forbids reusing event facts. The Nextcloud and Google calendar hosts answer
// robots.txt `Disallow: /` (generic host default); see docs/reports/community-events.md. RuT Berlin
// was excluded because its imprint forbids storing its data in databases.
// Licence notes: we copy facts only (title, date and time, the space's address). The `text` of
// each listing is a short neutral sentence this script writes; no descriptions, images or
// attachments are copied. Every listing links back to the event page or the space's calendar.
// Addresses and coordinates come from the existing catalog, the space's SpaceAPI, or
// OpenStreetMap Nominatim (© OpenStreetMap contributors, ODbL) where marked.
//
// Rules: window from today until --until; recurring series are expanded (RRULE subset: DAILY,
// WEEKLY, MONTHLY, YEARLY with INTERVAL, COUNT, UNTIL, BYDAY, BYMONTHDAY, BYMONTH, BYSETPOS;
// EXDATE; RECURRENCE-ID overrides) and capped at 4 occurrences per series or per repeated title.
// All-day, cancelled, private, members-only, online and off-site events are skipped.

import { createHash } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const CACHE = resolve(ROOT, '.local/community-catalog/sources/events');
const EXISTING = resolve(ROOT, 'catalog/community-germany-2026-12.json');
const DEFAULT_OUT = resolve(ROOT, 'catalog/community-events-upcoming.json');
const UA = 'community-catalog-import/1.0';
const SERIES_CAP = 4;
// Per-source caps keep one busy calendar from dominating the list; Berlin comes first.
const SOURCE_CAP = { Berlin: 30, other: 8 };
const DEFAULT_HOURS = 2;
const MAX_HOURS = 16; // longer entries are camps, room bookings or trips: skip

// key, display name, city, calendar page (https), feed URL, place at the space, default zone,
// terms page checked, optional location filter (`onlyAt`: LOCATION must contain it).
const FEEDS = [
  {
    key: 'xhain', name: 'xHain hack+makespace', city: 'Berlin',
    page: 'https://x-hain.de/en/calendar/',
    feed: 'https://files.x-hain.de/remote.php/dav/public-calendars/Yi63cicwgDnjaBHR?export',
    place: { label: 'xHain hack+makespace', address: 'Grünberger Straße 16, 10243 Berlin', lat_e6: 52512781, lon_e6: 13449798 },
    terms: 'https://x-hain.de/en/contact',
  },
  {
    key: 'cbase', name: 'c-base', city: 'Berlin',
    page: 'https://gallery.c-base.org/calendar/',
    feed: 'https://www.c-base.org/calendar/exported/events.ics',
    place: { label: 'c-base', address: 'Rungestraße 20, 10179 Berlin', lat_e6: 52512362, lon_e6: 13419821 },
    terms: 'https://www.c-base.org/impressum',
  },
  {
    key: 'attraktor', name: 'Attraktor', city: 'Hamburg',
    page: 'https://wiki.attraktor.org/Calendar',
    feed: 'https://wiki.attraktor.org/Calendar.ics',
    place: { label: 'Attraktor', address: 'Eschelsweg 4, 22767 Hamburg', lat_e6: 53549844, lon_e6: 9946661 },
    terms: 'https://wiki.attraktor.org/Attraktor_Wiki:General_disclaimer',
  },
  {
    key: 'ccchh', name: 'CCC Hamburg', city: 'Hamburg',
    page: 'https://hamburg.ccc.de/',
    feed: 'https://cloud.hamburg.ccc.de/remote.php/dav/public-calendars/QJAdExziSnNJEz5g/?export',
    place: { label: 'CCC Hamburg (Z9)', address: 'Zeiseweg 9, 22765 Hamburg', lat_e6: 53558360, lon_e6: 9944590 },
    terms: 'https://hamburg.ccc.de/imprint/',
  },
  {
    key: 'muccc', name: 'MuCCC', city: 'München',
    page: 'https://muc.ccc.de/de/calendar',
    feed: 'https://api.muc.ccc.de/events/public.ics',
    place: { label: 'MuCCC', address: 'Heßstraße 90, 80797 München', lat_e6: 48153670, lon_e6: 11560780 },
    terms: 'https://muc.ccc.de/de/contact',
  },
  {
    key: 'mumalab', name: 'Munich Maker Lab', city: 'München',
    page: 'https://munichmakerlab.de/',
    feed: 'https://calendar.google.com/calendar/ical/lbd0aa2rlahecp7juvp35hd0k0%40group.calendar.google.com/public/basic.ics',
    place: { label: 'Munich Maker Lab', address: 'Dachauer Straße 112h, 80636 München', lat_e6: 48158737, lon_e6: 11550381 },
    terms: 'https://munichmakerlab.de/imprint/',
  },
  {
    key: 'c3d2', name: 'C3D2', city: 'Dresden',
    page: 'https://c3d2.de/',
    feed: 'https://c3d2.de/hq.ics',
    place: { label: 'C3D2 (Zentralwerk)', address: 'Riesaer Straße 32, 01127 Dresden', lat_e6: 51081020, lon_e6: 13728580 },
    terms: 'https://c3d2.de/impressum.html',
  },
  {
    key: 'chaosdorf', name: 'Chaosdorf', city: 'Düsseldorf',
    page: 'https://chaosdorf.de/',
    feed: 'https://chaosdorf.de/~derf/cccd.ics',
    place: { label: 'Chaosdorf', address: 'Sonnenstraße 58, 40227 Düsseldorf', lat_e6: 51212610, lon_e6: 6799690 },
    terms: 'https://chaosdorf.de/impressum/',
  },
  {
    key: 'stratum0', name: 'Stratum 0', city: 'Braunschweig',
    page: 'https://stratum0.org/wiki/Termine',
    feed: 'https://stratum0.org/kalender/events.ics',
    place: { label: 'Stratum 0', address: 'Hamburger Straße 273a, 38114 Braunschweig', lat_e6: 52278566, lon_e6: 10521125 },
    terms: 'https://stratum0.org/wiki/Stratum_0:Impressum',
  },
  {
    key: 'labor', name: 'Das Labor', city: 'Bochum',
    page: 'https://wiki.das-labor.org/w/Termine',
    feed: 'https://das-labor.org/termine.ics',
    place: { label: 'Das Labor', address: 'Alleestraße 50, 44793 Bochum', lat_e6: 51480625, lon_e6: 7206578 },
    terms: 'https://wiki.das-labor.org/w/LaborWiki:Impressum',
  },
  {
    key: 'darmstadt', name: 'Chaos Computer Club Darmstadt', city: 'Darmstadt',
    page: 'https://www.chaos-darmstadt.de/',
    feed: 'https://api.chaos-darmstadt.de/public.ics',
    place: { label: 'CCC Darmstadt', address: 'Wilhelminenstraße 17, 64283 Darmstadt', lat_e6: 49870889, lon_e6: 8651222 },
    terms: 'https://www.chaos-darmstadt.de/impressum/',
  },
  {
    key: 'netz39', name: 'Netz39', city: 'Magdeburg',
    page: 'https://www.netz39.de/',
    feed: 'https://www.netz39.de/feed/eo-events/events.ics',
    place: { label: 'Netz39', address: 'Leibnizstraße 32, 39104 Magdeburg', lat_e6: 52119561, lon_e6: 11629398 },
    terms: 'https://www.netz39.de/impressum/',
  },
  {
    key: 'c3w', name: 'Chaos Computer Club Wien', city: 'Wien', zone: 'Europe/Vienna',
    page: 'https://c3w.at/',
    feed: 'https://c3w.at/calendar/c3w.ics',
    place: { label: 'Metalab / C3W', address: 'Rathausstraße 6, 1010 Wien', lat_e6: 48209372, lon_e6: 16356099 },
    terms: 'https://c3w.at/impressum/',
  },
  {
    key: 'realraum', name: 'realraum', city: 'Graz', zone: 'Europe/Vienna',
    page: 'https://realraum.at/',
    feed: 'https://status.realraum.at/ics/local_events.ics',
    place: { label: 'realraum', address: 'Brockmanngasse 15, 8010 Graz', lat_e6: 47065554, lon_e6: 15450435 },
    terms: 'https://realraum.at/impressum',
  },
  {
    key: 'cccbasel', name: 'CCC Basel', city: 'Muttenz (Basel)', zone: 'Europe/Zurich',
    page: 'https://ccc-basel.ch/pages/termine.html',
    feed: 'https://ccc-basel.ch/feeds/termine.ics',
    place: { label: 'CCC Basel', address: 'Birsfelderstrasse 6, 4132 Muttenz', lat_e6: 47532327, lon_e6: 7634231 },
    terms: 'https://ccc-basel.ch/pages/kontakt.html',
  },
];

// ---------- arguments ----------
const args = process.argv.slice(2);
const opt = (name) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
const OFFLINE = args.includes('--offline');
const UNTIL = opt('--until') ?? '2027-02-28';
const FROM = opt('--from') ?? new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Berlin' }).format(new Date());

// ---------- time zones ----------
const zoneOk = new Map();
function validZone(tz) {
  if (!zoneOk.has(tz)) {
    try { new Intl.DateTimeFormat('en', { timeZone: tz }); zoneOk.set(tz, true); } catch { zoneOk.set(tz, false); }
  }
  return zoneOk.get(tz);
}
const WINDOWS_ZONES = {
  'W. Europe Standard Time': 'Europe/Berlin', 'Romance Standard Time': 'Europe/Paris',
  'Central Europe Standard Time': 'Europe/Budapest', 'GMT Standard Time': 'Europe/London',
};
function normZone(tzid, fallback) {
  if (!tzid) return fallback;
  if (WINDOWS_ZONES[tzid]) return WINDOWS_ZONES[tzid];
  if (validZone(tzid)) return tzid;
  const m = tzid.match(/([A-Za-z]+\/[A-Za-z_+-]+)$/); // e.g. /freeassociation.sourceforge.net/Europe/Berlin
  return m && validZone(m[1]) ? m[1] : null;
}
const offsetFmt = new Map();
/** Offset of `tz` at instant `ms`, in minutes east of UTC. */
function offsetMin(ms, tz) {
  if (!offsetFmt.has(tz)) offsetFmt.set(tz, new Intl.DateTimeFormat('en-US', { timeZone: tz, timeZoneName: 'longOffset' }));
  const name = offsetFmt.get(tz).formatToParts(new Date(ms)).find((p) => p.type === 'timeZoneName').value;
  const m = name.match(/GMT([+-])(\d\d):(\d\d)/);
  return m ? (m[1] === '-' ? -1 : 1) * (Number(m[2]) * 60 + Number(m[3])) : 0;
}
/** Wall-clock time in `tz` to a UTC instant (ms). */
function zonedToMs(l, tz) {
  const guess = Date.UTC(l.y, l.mo - 1, l.d, l.h, l.mi, l.s);
  let t = guess - offsetMin(guess, tz) * 60000;
  const o2 = offsetMin(t, tz);
  t = guess - o2 * 60000;
  return t;
}
const pad = (n, w = 2) => String(n).padStart(w, '0');
/** ISO-8601 with the offset of `tz`, e.g. 2026-12-10T19:00:00+01:00. */
function isoIn(ms, tz) {
  const off = offsetMin(ms, tz);
  const d = new Date(ms + off * 60000);
  const sign = off < 0 ? '-' : '+';
  const a = Math.abs(off);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}T${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}:${pad(d.getUTCSeconds())}${sign}${pad(Math.floor(a / 60))}:${pad(a % 60)}`;
}

// ---------- iCalendar parsing ----------
function unescapeText(v) {
  return v.replace(/\\([\\;,nN])/g, (_, c) => (c === 'n' || c === 'N' ? '\n' : c));
}
/** Parse into a list of VEVENTs: { NAME: [{ params, value }] }. Other components are ignored. */
export function parseIcs(raw) {
  const lines = raw.replace(/\r\n/g, '\n').replace(/\n[ \t]/g, '').split('\n');
  const events = [];
  const stack = [];
  let cal = {};
  let cur = null;
  for (const line of lines) {
    if (!line) continue;
    if (line.startsWith('BEGIN:')) {
      const comp = line.slice(6).trim().toUpperCase();
      stack.push(comp);
      if (comp === 'VEVENT' && stack.length === 2) cur = {};
      continue;
    }
    if (line.startsWith('END:')) {
      const comp = stack.pop();
      if (comp === 'VEVENT' && cur) { events.push(cur); cur = null; }
      continue;
    }
    // name;param=value;param="v:al":value
    let i = 0, inQ = false;
    for (; i < line.length; i++) {
      const c = line[i];
      if (c === '"') inQ = !inQ;
      else if (c === ':' && !inQ) break;
    }
    const head = line.slice(0, i), value = line.slice(i + 1);
    const parts = head.split(';');
    const name = parts[0].toUpperCase();
    const params = {};
    for (const p of parts.slice(1)) {
      const eq = p.indexOf('=');
      if (eq > 0) params[p.slice(0, eq).toUpperCase()] = p.slice(eq + 1).replace(/^"|"$/g, '');
    }
    const target = cur ?? (stack.length === 1 ? cal : null);
    if (!target) continue;
    (target[name] ??= []).push({ params, value });
  }
  return { cal, events };
}
const prop = (ev, name) => ev[name]?.[0];
const text = (ev, name) => (prop(ev, name) ? unescapeText(prop(ev, name).value).trim() : '');

/** A DATE or DATE-TIME property: { allDay, local:{y,mo,d,h,mi,s}, zone (null=UTC) } */
function parseDate(p, calZone) {
  if (!p) return null;
  const m = p.value.trim().match(/^(\d{4})(\d\d)(\d\d)(?:T(\d\d)(\d\d)(\d\d)?(Z)?)?$/);
  if (!m) return null;
  const local = { y: +m[1], mo: +m[2], d: +m[3], h: +(m[4] ?? 0), mi: +(m[5] ?? 0), s: +(m[6] ?? 0) };
  const allDay = p.params.VALUE === 'DATE' || m[4] === undefined;
  const zone = m[7] ? 'UTC' : normZone(p.params.TZID, calZone);
  return { allDay, local, zone };
}
function durationMs(v) {
  const m = v?.match(/^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$/);
  if (!m) return null;
  const ms = (((+(m[2] ?? 0) * 7 + +(m[3] ?? 0)) * 24 + +(m[4] ?? 0)) * 60 + +(m[5] ?? 0)) * 60000 + +(m[6] ?? 0) * 1000;
  return m[1] === '-' ? -ms : ms;
}
const toMs = (dt) => (dt.zone === 'UTC' ? Date.UTC(dt.local.y, dt.local.mo - 1, dt.local.d, dt.local.h, dt.local.mi, dt.local.s) : zonedToMs(dt.local, dt.zone));

// ---------- recurrence (subset) ----------
const DAYS = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'];
const SUPPORTED = new Set(['FREQ', 'INTERVAL', 'COUNT', 'UNTIL', 'BYDAY', 'BYMONTHDAY', 'BYMONTH', 'BYSETPOS', 'WKST']);
function parseRrule(v) {
  const r = {};
  for (const kv of v.split(';')) { const [k, val] = kv.split('='); if (k) r[k.toUpperCase()] = val; }
  if (!['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'].includes(r.FREQ)) return null;
  if (Object.keys(r).some((k) => !SUPPORTED.has(k))) return null;
  const byday = r.BYDAY ? r.BYDAY.split(',').map((x) => { const m = x.match(/^([+-]?\d+)?(SU|MO|TU|WE|TH|FR|SA)$/); return m ? { n: m[1] ? +m[1] : 0, wd: DAYS.indexOf(m[2]) } : null; }) : null;
  if (byday?.includes(null)) return null;
  if (r.FREQ === 'YEARLY' && byday) return null;
  return {
    freq: r.FREQ, interval: Math.max(1, +(r.INTERVAL ?? 1)), count: r.COUNT ? +r.COUNT : null,
    until: r.UNTIL ?? null, byday, bymonthday: r.BYMONTHDAY ? r.BYMONTHDAY.split(',').map(Number) : null,
    bymonth: r.BYMONTH ? r.BYMONTH.split(',').map(Number) : null, bysetpos: r.BYSETPOS ? r.BYSETPOS.split(',').map(Number) : null,
    wkst: DAYS.indexOf(r.WKST ?? 'MO'),
  };
}
const dayNum = (y, mo, d) => Math.floor(Date.UTC(y, mo - 1, d) / 86400000);
const fromDayNum = (n) => { const d = new Date(n * 86400000); return { y: d.getUTCFullYear(), mo: d.getUTCMonth() + 1, d: d.getUTCDate() }; };
const daysInMonth = (y, mo) => new Date(Date.UTC(y, mo, 0)).getUTCDate();

/** Does local date (y,mo,d) match rule `r` started at `s` (local)? */
function matches(r, s, y, mo, d) {
  const wd = new Date(Date.UTC(y, mo - 1, d)).getUTCDay();
  if (r.bymonth && !r.bymonth.includes(mo)) return false;
  const dim = daysInMonth(y, mo);
  if (r.freq === 'DAILY') {
    if ((dayNum(y, mo, d) - dayNum(s.y, s.mo, s.d)) % r.interval) return false;
    return !r.byday || r.byday.some((b) => b.wd === wd);
  }
  if (r.freq === 'WEEKLY') {
    const wkStart = (n) => { const w = new Date(n * 86400000).getUTCDay(); return n - ((w - r.wkst + 7) % 7); };
    const weeks = Math.round((wkStart(dayNum(y, mo, d)) - wkStart(dayNum(s.y, s.mo, s.d))) / 7);
    if (weeks % r.interval) return false;
    const want = r.byday ? r.byday.map((b) => b.wd) : [new Date(Date.UTC(s.y, s.mo - 1, s.d)).getUTCDay()];
    return want.includes(wd);
  }
  if (r.freq === 'MONTHLY') {
    if (((y - s.y) * 12 + (mo - s.mo)) % r.interval) return false;
    if (r.bymonthday) return r.bymonthday.some((md) => (md > 0 ? md : dim + md + 1) === d);
    if (r.byday) {
      if (r.bysetpos) {
        const set = [];
        for (let i = 1; i <= dim; i++) {
          const w = new Date(Date.UTC(y, mo - 1, i)).getUTCDay();
          if (r.byday.some((b) => b.wd === w)) set.push(i);
        }
        return r.bysetpos.some((p) => (p > 0 ? set[p - 1] : set[set.length + p]) === d);
      }
      return r.byday.some((b) => {
        if (b.wd !== wd) return false;
        if (!b.n) return true;
        const nth = Math.floor((d - 1) / 7) + 1, fromEnd = -(Math.floor((dim - d) / 7) + 1);
        return b.n === nth || b.n === fromEnd;
      });
    }
    return d === s.d;
  }
  // YEARLY
  if ((y - s.y) % r.interval) return false;
  if (r.bymonthday) return (r.bymonth ?? [s.mo]).includes(mo) && r.bymonthday.includes(d);
  return mo === (r.bymonth ? mo : s.mo) && d === s.d;
}

/** Occurrence start instants (ms) of a recurring event within [fromMs, toMs). */
function expand(r, start, fromMs, toMsLimit) {
  const out = [];
  const zone = start.zone;
  let untilMs = Infinity;
  if (r.until) { const u = parseDate({ value: r.until, params: {} }, zone); if (u) untilMs = u.allDay ? toMs({ ...u, local: { ...u.local, h: 23, mi: 59, s: 59 } }) : toMs(u); }
  const s = start.local;
  const endDay = dayNum(...Object.values(fromDayNum(Math.floor(toMsLimit / 86400000) + 1)));
  let count = 0;
  for (let n = dayNum(s.y, s.mo, s.d); n <= endDay; n++) {
    const { y, mo, d } = fromDayNum(n);
    if (!matches(r, s, y, mo, d)) continue;
    const ms = toMs({ zone, local: { y, mo, d, h: s.h, mi: s.mi, s: s.s } });
    if (ms < toMs(start)) continue;
    if (ms > untilMs) break;
    count++;
    if (r.count && count > r.count) break;
    if (ms >= fromMs && ms < toMsLimit) out.push(ms);
  }
  return out;
}

// ---------- filters ----------
const SKIP_TITLE = /(fällt aus|faellt aus|abgesagt|cancel+ed|canceled|verschoben|postponed|privat|private|reserviert|reserved|blocked|geblockt|gesperrt|geschlossen|closed|intern\b|internal|members?[- ]only|nur für mitglieder|mitgliederversammlung|\bmv\b|vorstand|board meeting|putz|cleaning|aufräum|raumtausch|vermietung|miete\b|buchung|booking|aufbau|abbau|\btbd\b|\btba\b|platzhalter|placeholder|test\b|congress|\b39c3\b|\b40c3\b|plenum|mitglieder|vereinsarbeit|kassenprüfung|versicherung|treasurer|wahlverfahren|infra day|\[extern\]|teilnahme nur|in absprache|gymnasium|ganztagsangebot|macht schule|achtung|vorbehaltlich|\bdemo\b|planung|weihnachtsfeier|guests\]|scanner|^circle$|bootstrap meeting|fire alarm|fuck-muc|vereinsfreitag|c-radar|member-only)/i;
const SKIP_DESC = /(access:\s*intern|nur für mitglieder|members?[- ]only|nur mitglieder|nicht öffentlich|not public|non-public|private veranstaltung)/i;
const ONLINE = /(^https?:|online|jitsi|zoom|bigbluebutton|\bbbb\b|discord|matrix|stream only|virtuell|virtual)/i;

function locationOk(loc, feed) {
  if (!loc) return !feed.onlyAt;
  if (feed.onlyAt) return loc.includes(feed.onlyAt);
  if (ONLINE.test(loc)) return false;
  const codes = loc.match(/\b\d{4,5}\b/g) ?? [];
  const own = feed.place.address.match(/\b\d{4,5}\b(?=\s+\D)/g) ?? [];
  // A postcode that is not the space's own means the event happens elsewhere.
  if (codes.some((c) => !own.includes(c) && !feed.place.address.includes(c))) return false;
  // Another city named in the location means elsewhere too.
  const otherCity = /\b(berlin|hamburg|münchen|munich|köln|cologne|leipzig|dresden|frankfurt|stuttgart|düsseldorf|bochum|essen|dortmund|hannover|bremen|nürnberg|karlsruhe|darmstadt|braunschweig|magdeburg|wien|vienna|graz|basel|zürich|zurich|amsterdam|paris|london|potsdam)\b/i;
  const m = loc.match(otherCity);
  if (m && !feed.city.toLowerCase().includes(m[1].toLowerCase()) && !feed.place.address.toLowerCase().includes(m[1].toLowerCase())) return false;
  return true;
}

function describe(title, label) {
  const t = title.toLowerCase();
  if (/(workshop|kurs|course|einführung|einweisung|introduction|intro\b|schulung|training|tutorial|lötkurs|löten|soldering|repair|repaircafe|reparatur)/.test(t)) return `Workshop at ${label}.`;
  if (/(vortrag|talk|lecture|lesung|reading|präsentation|presentation|datenspuren|chaosradio)/.test(t)) return `Talk at ${label}.`;
  if (/(meetup|treffen|stammtisch|user group|usergroup|\bug\b|gruppe|group|café|cafe|frühstück|breakfast|runde)/.test(t)) return `Meetup at ${label}.`;
  if (/(open|offen|chaostreff|hacking|hackabend|hacknight|hack night|night|abend|evening|social|freitag|friday)/.test(t)) return `Open evening at ${label}.`;
  if (/(party|feier|fest\b|jam|konzert|concert|disco)/.test(t)) return `Community party at ${label}.`;
  return `Community event at ${label}.`;
}

// ---------- ids ----------
export function uuidV5ish(key) {
  const h = createHash('sha1').update(key).digest();
  h[6] = (h[6] & 0x0f) | 0x50;
  h[8] = (h[8] & 0x3f) | 0x80;
  const x = h.subarray(0, 16).toString('hex');
  return `${x.slice(0, 8)}-${x.slice(8, 12)}-${x.slice(12, 16)}-${x.slice(16, 20)}-${x.slice(20, 32)}`;
}
const UUID5 = /^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;

// ---------- feeds ----------
async function getFeed(feed) {
  const file = resolve(CACHE, `${feed.key}.ics`);
  if (OFFLINE) return readFile(file, 'utf8');
  const res = await fetch(feed.feed, { headers: { 'user-agent': UA, accept: 'text/calendar, */*' }, signal: AbortSignal.timeout(60000) });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const body = await res.text();
  if (!body.includes('BEGIN:VCALENDAR')) throw new Error('not an iCalendar feed');
  await mkdir(CACHE, { recursive: true });
  await writeFile(file, body);
  return body;
}

function eventsFrom(feed, raw, fromMs, untilMs, stats) {
  const { cal, events } = parseIcs(raw);
  const calZone = normZone(cal['X-WR-TIMEZONE']?.[0]?.value?.trim(), null) ?? 'Europe/Berlin';
  const outZone = feed.zone ?? 'Europe/Berlin';
  const overrides = new Map(); // uid -> Set of overridden original start ms
  for (const ev of events) {
    const rid = parseDate(prop(ev, 'RECURRENCE-ID'), calZone);
    if (rid && rid.zone) { const uid = text(ev, 'UID'); if (!overrides.has(uid)) overrides.set(uid, new Set()); overrides.get(uid).add(toMs(rid)); }
  }
  const out = [];
  const skip = (why) => { stats.skipped[why] = (stats.skipped[why] ?? 0) + 1; };
  for (const ev of events) {
    const uid = text(ev, 'UID');
    const title = text(ev, 'SUMMARY').replace(/\s+/g, ' ').trim();
    const start = parseDate(prop(ev, 'DTSTART'), calZone);
    if (!uid || !title || !start) { skip('incomplete'); continue; }
    if (start.allDay) { skip('all-day'); continue; }
    if (!start.zone) { skip('unknown zone'); continue; }
    const status = text(ev, 'STATUS').toUpperCase();
    const cls = text(ev, 'CLASS').toUpperCase();
    if (status === 'CANCELLED') { skip('cancelled'); continue; }
    if (cls === 'PRIVATE' || cls === 'CONFIDENTIAL') { skip('private'); continue; }
    if (SKIP_TITLE.test(title) || SKIP_DESC.test(text(ev, 'DESCRIPTION'))) { skip('private/cancelled/internal'); continue; }
    if (!locationOk(text(ev, 'LOCATION').replace(/\s+/g, ' '), feed)) { skip('off-site/online'); continue; }
    const startMs = toMs(start);
    const endP = parseDate(prop(ev, 'DTEND'), calZone);
    let dur = endP && endP.zone && !endP.allDay ? toMs(endP) - startMs : durationMs(prop(ev, 'DURATION')?.value?.trim());
    if (!dur || dur <= 0) dur = DEFAULT_HOURS * 3600000;
    if (dur > MAX_HOURS * 3600000) { skip('too long'); continue; }
    let starts;
    const rr = prop(ev, 'RRULE');
    if (rr && !prop(ev, 'RECURRENCE-ID')) {
      const rule = parseRrule(rr.value.trim());
      if (!rule) { skip('unsupported RRULE'); continue; }
      const ex = new Set();
      for (const p of ev.EXDATE ?? []) for (const v of p.value.split(',')) { const d = parseDate({ value: v, params: p.params }, start.zone); if (d && d.zone) ex.add(d.allDay ? `${d.local.y}-${d.local.mo}-${d.local.d}` : toMs(d)); }
      const over = overrides.get(uid) ?? new Set();
      starts = expand(rule, start, fromMs, untilMs).filter((ms) => {
        if (ex.has(ms) || over.has(ms)) return false;
        const l = new Date(ms + offsetMin(ms, start.zone) * 60000);
        return !ex.has(`${l.getUTCFullYear()}-${l.getUTCMonth() + 1}-${l.getUTCDate()}`);
      });
    } else {
      starts = startMs >= fromMs && startMs < untilMs ? [startMs] : [];
    }
    const url = text(ev, 'URL');
    const link = /^https:\/\/[^\s]+$/.test(url) && url.length <= 2000 ? url : feed.page;
    for (const ms of starts) {
      const starts_at = isoIn(ms, outZone);
      out.push({
        series: uid,
        id: uuidV5ish(`ics:${feed.feed}#${uid}#${starts_at}`),
        source: { name: feed.name, url: link },
        item: {
          title: title.slice(0, 200),
          text: describe(title, feed.place.label),
          starts_at,
          ends_at: isoIn(ms + dur, outZone),
          timezone: outZone,
          place: { ...feed.place },
        },
      });
    }
  }
  return out;
}

// Same title (ignoring punctuation and a trailing note in parentheses), start and place.
const dedupeKey = (e) => `${e.item.title.toLowerCase().replace(/\s*\([^)]*\)\s*$/, '').replace(/[^\p{L}\p{N}]+/gu, '')}|${Date.parse(e.item.starts_at)}|${e.item.place.address}`;

async function build() {
  const out = opt('--out') ? resolve(opt('--out')) : DEFAULT_OUT;
  const fromMs = zonedToMs({ ...ymd(FROM), h: 0, mi: 0, s: 0 }, 'Europe/Berlin');
  const untilMs = zonedToMs({ ...ymd(UNTIL), h: 0, mi: 0, s: 0 }, 'Europe/Berlin') + 86400000;
  const existing = JSON.parse(await readFile(EXISTING, 'utf8')).events.filter((e) => Date.parse(e.item.ends_at) > fromMs);
  const seen = new Set(existing.map(dedupeKey));
  const all = [...existing];
  const report = [];
  for (const feed of FEEDS) {
    const stats = { skipped: {} };
    let list = [];
    try {
      list = eventsFrom(feed, await getFeed(feed), fromMs, untilMs, stats);
    } catch (e) {
      report.push({ source: feed.name, city: feed.city, count: 0, error: String(e.message ?? e) });
      continue;
    }
    list.sort((a, b) => Date.parse(a.item.starts_at) - Date.parse(b.item.starts_at));
    // Number each entry within its series and its title, then take first occurrences of every
    // series before second ones, so a capped source still shows its variety.
    const perSeries = new Map(), perTitle = new Map();
    let dup = 0;
    const ranked = [];
    for (const e of list) {
      const k = dedupeKey(e);
      if (seen.has(k)) { dup++; continue; }
      const tkey = e.item.title.toLowerCase().replace(/[\d\W]+/g, ' ').trim();
      const s = perSeries.get(e.series) ?? 0, t = perTitle.get(tkey) ?? 0;
      perSeries.set(e.series, s + 1); perTitle.set(tkey, t + 1);
      if (s >= SERIES_CAP || t >= SERIES_CAP) continue;
      ranked.push({ e, k, rank: Math.max(s, t) });
    }
    ranked.sort((a, b) => a.rank - b.rank || Date.parse(a.e.item.starts_at) - Date.parse(b.e.item.starts_at));
    const cap = SOURCE_CAP[feed.city] ?? SOURCE_CAP.other;
    const chosen = [];
    for (const r of ranked) if (chosen.length < cap && !seen.has(r.k)) { seen.add(r.k); chosen.push(r); }
    const capped = list.length - dup - chosen.length;
    for (const { e } of chosen) { delete e.series; all.push(e); }
    const kept = chosen.length;
    report.push({ source: feed.name, city: feed.city, count: kept, capped, duplicates: dup, skipped: stats.skipped });
  }
  all.sort((a, b) => Date.parse(a.item.starts_at) - Date.parse(b.item.starts_at) || a.id.localeCompare(b.id));
  await writeFile(out, `${JSON.stringify({ spaces: [], events: all }, null, 2)}\n`);
  console.log(`window ${FROM} .. ${UNTIL}; wrote ${all.length} events (${existing.length} kept from ${EXISTING.replace(`${ROOT}/`, '')}) to ${out.replace(`${ROOT}/`, '')}`);
  for (const r of report) console.log(`  ${r.source.padEnd(34)} ${r.city.padEnd(16)} ${String(r.count).padStart(3)}${r.error ? `  ERROR ${r.error}` : `  (capped ${r.capped}, dup ${r.duplicates}, skipped ${JSON.stringify(r.skipped)})`}`);
  const byCity = {};
  for (const e of all) { const c = cityOf(e); byCity[c] = (byCity[c] ?? 0) + 1; }
  console.log('per city:', Object.entries(byCity).sort((a, b) => b[1] - a[1]).map(([c, n]) => `${c} ${n}`).join(', '));
  if (all.length) console.log(`range: ${all[0].item.starts_at} .. ${all.at(-1).item.starts_at}`);
}
function ymd(s) { const m = s.match(/^(\d{4})-(\d\d)-(\d\d)$/); if (!m) throw new Error(`bad date ${s}`); return { y: +m[1], mo: +m[2], d: +m[3] }; }
function cityOf(e) {
  const m = e.item.place.address.match(/\b\d{4,5}\s+([^,]+)$/);
  return m ? m[1].replace(/\s*\(.*\)$/, '') : '?';
}

// ---------- --check ----------
async function check(file) {
  const errors = [];
  const data = JSON.parse(await readFile(file, 'utf8'));
  const fromMs = zonedToMs({ ...ymd(FROM), h: 0, mi: 0, s: 0 }, 'Europe/Berlin');
  const untilMs = zonedToMs({ ...ymd(UNTIL), h: 0, mi: 0, s: 0 }, 'Europe/Berlin') + 86400000;
  if (!Array.isArray(data.spaces) || !Array.isArray(data.events)) errors.push('manifest needs spaces[] and events[]');
  const keys = Object.keys(data).filter((k) => !['spaces', 'events'].includes(k));
  if (keys.length) errors.push(`unknown top-level keys: ${keys}`);
  const ids = new Set();
  const ITEM_KEYS = ['title', 'text', 'starts_at', 'ends_at', 'timezone', 'place', 'interests'];
  const ISO = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)$/;
  for (const e of data.events ?? []) {
    const id = e.id, it = e.item ?? {}, err = (m) => errors.push(`${id}: ${m}`);
    if (ids.has(id)) err('duplicate id'); ids.add(id);
    if (!UUID5.test(id ?? '')) err('id is not a lowercase version-5 UUID');
    if (Object.keys(e).some((k) => !['id', 'source', 'item'].includes(k))) err('unknown event keys');
    if (!e.source?.name || e.source.name.length > 120) err('source.name missing or too long');
    try { const u = new URL(e.source?.url); if (u.protocol !== 'https:' || u.username || u.password) err('source.url must be https'); } catch { err('source.url invalid'); }
    if ((e.source?.url ?? '').length > 2000) err('source.url too long');
    for (const k of Object.keys(it)) if (!ITEM_KEYS.includes(k)) err(`item key not allowed: ${k}`);
    if ('media' in it || 'external' in it) err('media/external not allowed');
    if (typeof it.title !== 'string' || !it.title.trim() || [...it.title].length > 200) err('title 1..200 chars');
    if (it.text !== undefined && (typeof it.text !== 'string' || [...it.text].length > 4000)) err('text up to 4000 chars');
    if (!ISO.test(it.starts_at ?? '') || !ISO.test(it.ends_at ?? '')) { err('starts_at/ends_at must be ISO-8601 with offset'); continue; }
    const s = Date.parse(it.starts_at), en = Date.parse(it.ends_at);
    if (!(en > s)) err('ends_at must be after starts_at');
    if (en - s > 31 * 86400000) err('longer than 31 days');
    if (!(en > fromMs && s < untilMs)) err(`outside window ${FROM}..${UNTIL}`);
    if (!/^[A-Za-z0-9_/+-]{1,64}$/.test(it.timezone ?? '') || !validZone(it.timezone)) err('timezone invalid');
    const p = it.place;
    if (!p || Object.keys(p).some((k) => !['label', 'address', 'lat_e6', 'lon_e6'].includes(k))) err('place invalid');
    else {
      if (typeof p.address !== 'string' || [...p.address.trim()].length < 3 || [...p.address].length > 300) err('place.address required');
      if (p.label !== undefined && (typeof p.label !== 'string' || [...p.label].length > 120)) err('place.label too long');
      if (!Number.isInteger(p.lat_e6) || Math.abs(p.lat_e6) > 90e6 || !Number.isInteger(p.lon_e6) || Math.abs(p.lon_e6) > 180e6) err('lat_e6/lon_e6 required');
    }
    if (it.interests !== undefined && !(Array.isArray(it.interests) && it.interests.length <= 5 && it.interests.every((i) => /^[a-z0-9_-]{1,40}$/.test(i)))) err('interests invalid');
  }
  const existing = JSON.parse(await readFile(EXISTING, 'utf8')).events;
  for (const e of existing) if (Date.parse(e.item.ends_at) > fromMs && !ids.has(e.id)) errors.push(`existing event missing: ${e.id} ${e.item.title}`);
  const dups = new Map();
  for (const e of data.events ?? []) { const k = e.item && dedupeKey(e); if (dups.has(k)) errors.push(`${e.id}: duplicate of ${dups.get(k)}`); dups.set(k, e.id); }
  if (errors.length) { console.error(errors.join('\n')); console.error(`check failed: ${errors.length} problem(s)`); process.exit(1); }
  console.log(`check ok: ${data.events.length} events, window ${FROM}..${UNTIL}`);
}

if (opt('--check')) await check(resolve(opt('--check')));
else await build();
