/**
 * Where you are shown to people you've met (docs/specs/people-location.md). Privacy first:
 *
 * - Your home city is set once (About me). This device notices when you are in another city:
 *   browser geolocation (coarse, rounded on the device before anything else sees it) mapped to a
 *   city and area name, or a city you pick by hand. A manual pick always wins until you ask
 *   for your location again.
 * - Only the names (city, area, country) are shared, end-to-end encrypted in your private
 *   profile, which only people you've met can open (core `profile_location_set`). The server
 *   never gets coordinates; the coarse point stays on this device to draw the map circle.
 *
 * The Apple app mirrors this in `OwnLocation.swift` (CoreLocation with reduced accuracy).
 */
import { privatePrefs } from "./secure-store";
import { backend } from "./backend";
import { t } from "./i18n";
import { demo } from "./demo";
import { observable } from "./store";
import { knownCity, KNOWN_CITIES, currentPosition, distanceMetres, reverseArea } from "./places";
import type { GeoPoint } from "./types";


export type LocationSource = "home" | "device" | "manual";

export interface ShownLocation {
  city: string;
  area?: string;
  country?: string;
  source: LocationSource;
  /** ms */
  at: number;
  /** Coarse point for the map circle: never shared. */
  point?: GeoPoint;
}

interface Stored {
  current: ShownLocation | null;
  /** "Update when I travel": check the city when People opens (no prompt once allowed). */
  auto: boolean;
  /** Times the "pull down" hint was shown; it stops after HINT_TIMES or once the panel opened. */
  hints: number;
  lastCheck: number;
}

const KEY = "socialhub-own-location-v1";
export const HINT_TIMES = 2;
/** Grid the device position is rounded to before any lookup (about 5 km). */
export const COARSE_DEGREES = 0.05;
/** Circle drawn around an area (m), and around a whole city. */
export const AREA_RADIUS_M = 2500;
export const CITY_RADIUS_M = 9000;
const AUTO_EVERY_MS = 30 * 60_000;
const KNOWN_CITY_KM = 30;

function load(): Stored {
  try {
    const saved = JSON.parse(privatePrefs.get(KEY) ?? "null") as Partial<Stored> | null;
    if (saved) return { current: saved.current ?? null, auto: saved.auto ?? false, hints: saved.hints ?? 0, lastCheck: saved.lastCheck ?? 0 };
  } catch {
    /* Storage unavailable: keep this visit's state in memory. */
  }
  return { current: null, auto: false, hints: 0, lastCheck: 0 };
}

export const ownLocation = observable<Stored>(load());

function save() {
  try {
    privatePrefs.set(KEY, JSON.stringify(ownLocation));
  } catch {
    /* Storage unavailable. */
  }
}

/** Round a position to the coarse grid: the finest point this code ever keeps. */
export function coarsen(point: GeoPoint): GeoPoint {
  const round = (value: number) => Math.round(value / COARSE_DEGREES) * COARSE_DEGREES;
  return { latitude: Number(round(point.latitude).toFixed(4)), longitude: Number(round(point.longitude).toFixed(4)) };
}

/** Nearest fixture city within KNOWN_CITY_KM (offline fallback). */
export function nearestKnownCity(point: GeoPoint): string | undefined {
  let best: [string, number] | undefined;
  for (const [name, centre] of Object.entries(KNOWN_CITIES)) {
    const metres = distanceMetres(point, centre);
    if (metres <= KNOWN_CITY_KM * 1000 && (!best || metres < best[1])) best = [name, metres];
  }
  return best ? best[0][0].toLocaleUpperCase("en") + best[0].slice(1) : undefined;
}

export function homeCity(): string | undefined {
  return (demo.me.privateHomeCity || demo.me.homeCity || "").split(",")[0].trim() || undefined;
}

/** "Berlin Mitte", "Lisbon", or the home city. */
export function shownPlace(location = ownLocation.current, home = homeCity()): string | undefined {
  if (location) return location.area && location.area !== location.city ? t("people.placeWithArea", { city: location.city, area: location.area }) : location.city;
  return home;
}

/** Where to draw the circle: the coarse point, else the city's centre. */
export function shownPoint(location = ownLocation.current, home = homeCity()): GeoPoint | undefined {
  return location?.point ?? knownCity(location?.city ?? home);
}

export function shownRadius(location = ownLocation.current): number {
  return location?.area ? AREA_RADIUS_M : CITY_RADIUS_M;
}

const sameKey = (a?: string, b?: string) => (a ?? "").trim().toLocaleLowerCase() === (b ?? "").trim().toLocaleLowerCase();

/** Apply locally (the People order uses `me.currentCity`) and share the names with people you've met. */
async function apply(next: ShownLocation | null) {
  const previous = ownLocation.current;
  ownLocation.current = next;
  save();
  demo.me.currentCity = next?.city ?? homeCity() ?? demo.me.currentCity ?? null;
  const unchanged = sameKey(previous?.city, next?.city) && sameKey(previous?.area, next?.area) && previous?.source === next?.source;
  if (unchanged) return;
  const share = backend().location;
  if (share) {
    await share.set(next ? { city: next.city, ...(next.area ? { area: next.area } : {}), ...(next.country ? { country: next.country } : {}), source: next.source, at: next.at } : null);
  }
}

/** A city (and optional area) chosen by hand; `point` only draws the circle here. */
export async function chooseLocation(city: string, area?: string, point?: GeoPoint, country?: string) {
  const clean = city.split(",")[0].trim();
  if (!clean) return;
  ownLocation.auto = false;
  const home = homeCity();
  if (!area && home && sameKey(clean, home)) return backHome();
  await apply({ city: clean, area: area?.trim() || undefined, country, source: "manual", at: Date.now(), point: point ? coarsen(point) : knownCity(clean) });
}

/** Shown in your home city again (nothing about your whereabouts is shared). */
export async function backHome() {
  await apply(null);
}

/**
 * Ask this device where it is (coarse): the city or area you would be shown in, or null for your
 * home city. Nothing is changed or shared yet. Fails with the browser's error (denied, unavailable).
 */
export async function detectLocation(): Promise<ShownLocation | null> {
  const position = await currentPosition({ enableHighAccuracy: false, timeout: 10_000, maximumAge: 10 * 60_000 });
  const point = coarsen({ latitude: position.coords.latitude, longitude: position.coords.longitude });
  const named = await reverseArea(point).catch(() => undefined);
  const city = named?.city ?? nearestKnownCity(point);
  if (!city) throw new Error("unknown_city");
  const home = homeCity();
  if (home && sameKey(city, home) && !named?.area) return null;
  return { city, area: named?.area, country: named?.country, source: "device", at: Date.now(), point };
}

/** Show you where this device is. Turns on "Update when I travel". */
export async function showDetected(found: ShownLocation | null) {
  ownLocation.auto = true;
  ownLocation.lastCheck = Date.now();
  await apply(found);
}

/** Ask this device and show you around that city or area right away. */
export async function useDeviceLocation(): Promise<ShownLocation | null> {
  const found = await detectLocation();
  await showDetected(found);
  return found;
}

/** "Update when I travel": check at most every 30 min, and only when no prompt would appear. */
export async function autoCheck(granted: () => Promise<boolean>) {
  if (!ownLocation.auto || Date.now() - ownLocation.lastCheck < AUTO_EVERY_MS) return;
  if (!(await granted())) return;
  await useDeviceLocation().catch(() => undefined);
}

export function setAuto(on: boolean) {
  ownLocation.auto = on;
  save();
}

/** Count one People visit for the pull hint; true while it should still show. */
export function takeHint(): boolean {
  if (ownLocation.hints >= HINT_TIMES) return false;
  ownLocation.hints += 1;
  save();
  return true;
}

/** The panel was opened: the hint has done its job. */
export function hintDone() {
  if (ownLocation.hints >= HINT_TIMES) return;
  ownLocation.hints = HINT_TIMES;
  save();
}

/** You as the People order sees you: the saved location wins over the stored current city. */
export function locatedMe<T extends { currentCity?: string | null }>(me: T): T {
  const city = ownLocation.current?.city;
  return city && city !== me.currentCity ? { ...me, currentCity: city } : me;
}
