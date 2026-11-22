/**
 * "Friends around …" title for the People map. The level (city → state → country →
 * continent → the world) is decided deterministically from the view:
 *   1. a floor from the zoom level,
 *   2. a floor from the size of the visible area (its shorter side, in km),
 *   3. a step up for each level at which the sampled points of the view (the four
 *      quadrants) name more than one place.
 * Geocoding (Photon reverse, rounded to the level's precision and cached per level) only
 * supplies the names: the centre's name at the chosen level, and the samples' names to
 * detect a crossing. Privacy: the lookups send the viewed area to Photon (prototype only;
 * production should self-host the geocoder).
 */
import type { AreaNames } from "./places";

export type AreaLevel = "city" | "state" | "country" | "continent" | "world";
export const LEVELS: AreaLevel[] = ["city", "state", "country", "continent", "world"];

export interface MapView {
  center: { latitude: number; longitude: number };
  zoom: number;
  /** [south, west, north, east] */
  bounds: [number, number, number, number];
}

/** Level floor from the zoom alone. */
export function levelForZoom(zoom: number): AreaLevel {
  if (zoom >= 10) return "city";
  if (zoom >= 7) return "state";
  if (zoom >= 5) return "country";
  if (zoom >= 3) return "continent";
  return "world";
}

/** Shorter side of the visible area in km (a wide desktop view doesn't count its width). */
export function viewSpanKm([south, west, north, east]: MapView["bounds"]) {
  const latitude = ((south + north) / 2) * (Math.PI / 180);
  const height = (north - south) * 111.2;
  const width = Math.min(360, east - west) * 111.2 * Math.cos(latitude);
  return Math.min(height, width);
}

/** Level floor from the visible area's size: a view this big can't be one city (etc.). */
export function levelForSpan(bounds: MapView["bounds"]): AreaLevel {
  const km = viewSpanKm(bounds);
  if (bounds[3] - bounds[1] >= 180 || km >= 7000) return "world";
  if (km >= 2500) return "continent";
  if (km >= 600) return "country";
  if (km >= 150) return "state";
  return "city";
}

/** The level for a view before any crossing check: the larger of both floors. */
export function levelFloor(view: MapView): AreaLevel {
  return LEVELS[Math.max(LEVELS.indexOf(levelForZoom(view.zoom)), LEVELS.indexOf(levelForSpan(view.bounds)))];
}

// ISO country code → continent (enough for a demo; unknown codes fall back to "the world").
const EUROPE = "AD AL AT BA BE BG BY CH CY CZ DE DK EE ES FI FO FR GB GG GI GR HR HU IE IM IS IT JE LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS RU SE SI SK SM UA VA XK";
const ASIA = "AE AF AM AZ BD BH BN BT CN GE HK ID IL IN IQ IR JO JP KG KH KP KR KW KZ LA LB LK MM MN MO MV MY NP OM PH PK PS QA SA SG SY TH TJ TL TM TR TW UZ VN YE";
const AFRICA = "AO BF BI BJ BW CD CF CG CI CM CV DJ DZ EG ER ET GA GH GM GN GQ GW KE KM LR LS LY MA MG ML MR MU MW MZ NA NE NG RW SC SD SL SN SO SS ST SZ TD TG TN TZ UG ZA ZM ZW";
const NORTH_AMERICA = "AG BB BS BZ CA CR CU DM DO GD GL GT HN HT JM KN LC MX NI PA PR SV TT US VC";
const SOUTH_AMERICA = "AR BO BR CL CO EC GY PE PY SR UY VE";
const OCEANIA = "AU FJ KI MH FM NR NZ PG PW SB TO TV VU WS";
const CONTINENTS: [string, string][] = [
  ["Europe", EUROPE],
  ["Asia", ASIA],
  ["Africa", AFRICA],
  ["North America", NORTH_AMERICA],
  ["South America", SOUTH_AMERICA],
  ["Oceania", OCEANIA],
];
export function continentOf(countryCode: string | undefined) {
  if (!countryCode) return undefined;
  return CONTINENTS.find(([, codes]) => codes.split(" ").includes(countryCode.toUpperCase()))?.[0];
}

function nameAt(names: AreaNames | null, level: AreaLevel) {
  if (!names) return undefined;
  if (level === "continent") return continentOf(names.countryCode);
  if (level === "world") return "the world";
  return names[level];
}

/** Request precision per level: never send a finer position than the title needs. */
export function roundFor(level: AreaLevel, value: number) {
  const decimals = level === "city" ? 2 : level === "state" ? 1 : 0;
  return Number(value.toFixed(decimals));
}

type Lookup = (latitude: number, longitude: number) => Promise<AreaNames | null>;
const cache = new Map<string, Promise<AreaNames | null>>();
export function clearAreaCache() {
  cache.clear();
}

// Levels with their own lookup precision; continent and the world reuse country names.
const LOOKUP_LEVELS: AreaLevel[] = ["city", "state", "country"];
const lookupLevel = (level: AreaLevel) => (LOOKUP_LEVELS.includes(level) ? level : "country");
const wrap = (longitude: number) => ((((longitude + 180) % 360) + 360) % 360) - 180;
const keyFor = (level: AreaLevel, latitude: number, longitude: number) =>
  `${level}:${roundFor(level, latitude)},${roundFor(level, wrap(longitude))}`;

// Photon is a shared public service that refuses bursts: at most two lookups at a time,
// newest first (an older view's lookups are the ones that may wait).
const MAX_LOOKUPS = 2;
let active = 0;
const waiting: (() => void)[] = [];
async function queued<T>(task: () => Promise<T>): Promise<T> {
  if (active >= MAX_LOOKUPS) await new Promise<void>((resolve) => waiting.push(resolve));
  active++;
  try {
    return await task();
  } finally {
    active--;
    waiting.pop()?.();
  }
}

const NOT_CACHED = new Error("not cached");

/** A cached answer, or a (queued) lookup; `cacheOnly` never goes to the network. */
function cached(lookup: Lookup, level: AreaLevel, latitude: number, longitude: number, cacheOnly = false) {
  level = lookupLevel(level);
  const key = keyFor(level, latitude, longitude);
  let entry = cache.get(key);
  if (!entry && cacheOnly) return Promise.reject(NOT_CACHED);
  if (!entry) {
    const lat = roundFor(level, latitude);
    const lon = roundFor(level, wrap(longitude));
    entry = queued(() => lookup(lat, lon));
    cache.set(key, entry);
    entry.then(
      // One answer names every coarser level too (the same point's state and country), so
      // zooming out over the same place needs no new lookup for the centre.
      (names) => {
        if (!names) return;
        for (const coarser of LOOKUP_LEVELS.slice(LOOKUP_LEVELS.indexOf(level) + 1)) {
          const coarserKey = keyFor(coarser, latitude, longitude);
          if (!cache.has(coarserKey)) cache.set(coarserKey, Promise.resolve(names));
        }
      },
      () => cache.delete(key),
    );
  }
  return entry;
}

/**
 * Names the app already knows (the user's own city and country) go into the cache for
 * every level, so zooming out over your own city never depends on the geocoder: even
 * with Photon unreachable the title steps Berlin → Brandenburg → Germany → Europe → the
 * world. Existing (looked-up) entries are kept.
 */
export function seedArea(point: { latitude: number; longitude: number }, names: AreaNames) {
  // The cells right around the point at each level's precision (the view's centre drifts
  // a little while zooming): about ±2 km for the city, ±10 km for the state (the city-state
  // step names the state around it) and ±100 km for the country.
  const around: [AreaLevel, number, number][] = [
    ["city", 0.01, 2],
    ["state", 0.1, 1],
    ["country", 1, 1],
  ];
  for (const [level, step, reach] of around)
    for (let dy = -reach; dy <= reach; dy++)
      for (let dx = -reach; dx <= reach; dx++) {
        const key = keyFor(level, point.latitude + dy * step, point.longitude + dx * step);
        if (!cache.has(key)) cache.set(key, Promise.resolve(level === "country" ? { country: names.country, countryCode: names.countryCode } : names));
      }
}

/** ISO codes for the countries the demo's cities are in (the continent step needs one). */
export const COUNTRY_CODES: Record<string, string> = {
  Germany: "DE",
  Portugal: "PT",
  Denmark: "DK",
  Austria: "AT",
  Czechia: "CZ",
  France: "FR",
  Netherlands: "NL",
  Poland: "PL",
  "United Kingdom": "GB",
  "United States": "US",
};

// City-states enclosed by a single state: the step past the city when the lookups around
// it don't name the surrounding state (or fail).
const SURROUNDING_STATE: Record<string, string> = {
  Berlin: "Brandenburg",
  Vienna: "Lower Austria",
  Bremen: "Lower Saxony",
  Prague: "Central Bohemian Region",
};

/**
 * The area name for a view: start at `levelFloor` and step up while the view's sampled
 * points name different places at that level. Rejects on network errors (the caller keeps
 * the last known title).
 */
export interface AreaTitleOptions {
  /** Answer only from the cache (no network): instant, for the first title of a view. */
  cacheOnly?: boolean;
  /** How long the crossing samples may take; late ones count as unknown (default 1.5 s). */
  sampleBudgetMs?: number;
}

/** A sample that hasn't answered within the budget counts as unknown (null). */
function withBudget<T>(promise: Promise<T | null>, ms: number) {
  return Promise.race([promise, new Promise<null>((resolve) => setTimeout(() => resolve(null), ms))]);
}

/** The area name for a view and the level it names (see `areaTitle`). */
export async function areaFor(view: MapView, lookup: Lookup, options: AreaTitleOptions = {}): Promise<{ name: string; level: AreaLevel }> {
  const budget = options.sampleBudgetMs ?? 1500;
  const only = !!options.cacheOnly;
  const startIndex = LEVELS.indexOf(levelFloor(view));
  if (LEVELS[startIndex] === "world") return { name: "the world", level: "world" };
  const [south, west, north, east] = view.bounds;
  const { latitude, longitude } = view.center;
  // The quadrants' centres (halfway to each corner): the bulk of the view, not its far
  // edges, so a wide desktop map of Berlin still says Berlin.
  const points: [number, number][] = [
    [(latitude + north) / 2, (longitude + west) / 2],
    [(latitude + north) / 2, (longitude + east) / 2],
    [(latitude + south) / 2, (longitude + west) / 2],
    [(latitude + south) / 2, (longitude + east) / 2],
  ];
  const at = (level: AreaLevel) =>
    Promise.all([
      cached(lookup, level, latitude, longitude, only),
      ...points.map(([lat, lon]) => withBudget(cached(lookup, level, lat, lon, only).catch(() => null), budget)),
    ]);
  for (let index = startIndex; index < LEVELS.length; index++) {
    const current = LEVELS[index];
    if (current === "world") return { name: "the world", level: "world" };
    // Looked up at each level's own precision (continent reuses the country lookups).
    const [center, ...samples] = await at(current);
    // City-states (Berlin, Hamburg, Vienna…): their state is the city itself (Photon often
    // gives none), so the step past the city names the surrounding state.
    if (current === "state" && center?.city && (!center.state || center.state === center.city)) {
      const statesOf = (list: (AreaNames | null)[]) =>
        new Set(list.filter((names): names is AreaNames => !!names?.state && names.state !== names.city).map((names) => names.state!));
      const enclosing = SURROUNDING_STATE[center.city];
      let around = statesOf(samples);
      // A known enclosing state (Berlin → Brandenburg) is the name; the samples only decide
      // whether the view reaches further (another state in view → the country).
      if (enclosing) {
        if ([...around].some((state) => state !== enclosing)) continue;
        return { name: enclosing, level: current };
      }
      // All samples inside the city: ask at the view's corners.
      if (!around.size)
        around = statesOf(
          await Promise.all([north, south].flatMap((lat) => [west, east].map((lon) => withBudget(cached(lookup, current, lat, lon, only).catch(() => null), budget)))),
        );
      if (around.size === 1) return { name: [...around][0], level: current };
      // Several states around it, or none known: the next level up (never back to the city).
      continue;
    }
    const here = nameAt(center, current);
    if (!here) continue;
    // Samples over sea or outside any area say nothing; only a different name steps up.
    const crosses = samples.some((sample) => {
      const there = nameAt(sample, current);
      return !!there && there !== here;
    });
    if (!crosses) return { name: here, level: current };
  }
  return { name: "the world", level: "world" };
}

export async function areaTitle(view: MapView, lookup: Lookup, options: AreaTitleOptions = {}): Promise<string> {
  return (await areaFor(view, lookup, options)).name;
}
