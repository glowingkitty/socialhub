/**
 * What Home shows now. The last plan is kept sealed in this browser, so the first view is there at
 * once and offline; a new one replaces it only while nobody is scrolling or about to tap.
 */
import { privatePrefs } from "../secure-store";
import { observable } from "../store";
import { coreLoaded, hideCard, loadCore, makePlan, makeVisitorPlan, type Plan, type VisitorPlan } from "./core";
import { notePlaces, planInput, utcOffset, visitorInput, type SeenPlaces } from "./data";

const KEY = "socialhub-home-v1";
const SEEN = "socialhub-home-seen-v1";
const MAX_SEEN = 400;
/** A kept plan older than this is not worth showing first: its words name another part of the day. */
const KEPT_MS = 12 * 3_600_000;
/** After a scroll, touch or pointer move the page stands still for this long. */
export const CALM_MS = 1500;

interface Kept { at: number; plan?: Plan; places: SeenPlaces }
const read = <T>(key: typeof KEY | typeof SEEN, fallback: T): T => {
  try { return (JSON.parse(privatePrefs.get(key) ?? "null") as T | null) ?? fallback; } catch { return fallback; }
};
let kept = read<Kept>(KEY, { at: 0, places: {} });
let seen = new Set(read<string[]>(SEEN, []));

export const homeState = observable({
  plan: (kept.plan && Date.now() - kept.at < KEPT_MS ? kept.plan : null) as Plan | null,
  visitor: null as VisitorPlan | null,
  failed: false,
});
const words = (plan: Plan | null) => (plan ? JSON.stringify([plan.greeting, plan.sections, plan.more]) : "");

let busyUntil = 0;
export const stirred = () => { busyUntil = Date.now() + CALM_MS; };
/** How long until the page may change, 0 for now. */
export const calmIn = () => Math.max(0, busyUntil - Date.now());

export async function refreshHome(visitor: boolean): Promise<void> {
  if (!coreLoaded()) {
    try { await loadCore(); } catch { homeState.failed = true; return; }
  }
  homeState.failed = false;
  const now = Date.now();
  if (visitor) {
    const next = makeVisitorPlan(visitorInput(now));
    if (JSON.stringify(next) !== JSON.stringify(homeState.visitor)) homeState.visitor = next;
    return;
  }
  const places = notePlaces(kept.places, now);
  const next = makePlan(planInput(now, kept.plan?.history, seen, places));
  if (JSON.stringify([next, places]) !== JSON.stringify([kept.plan, kept.places])) {
    kept = { at: now, plan: next, places };
    privatePrefs.set(KEY, JSON.stringify(kept));
  }
  if (words(next) !== words(homeState.plan)) homeState.plan = next;
}

/** "Not now" (until tomorrow) and "Don't suggest again": the card goes at once. */
export async function hideFromHome(key: string, forGood: boolean) {
  if (!kept.plan) return;
  const now = Date.now();
  await loadCore();
  const history = hideCard({ history: kept.plan.history, key, now_ms: now, utc_offset: utcOffset(now), for_good: forGood });
  kept = { ...kept, plan: { ...kept.plan, history } };
  privatePrefs.set(KEY, JSON.stringify(kept));
  await refreshHome(false);
}

/** A post was on screen on Home: it isn't suggested there again. Stays on this device. */
export function markSeen(id: string) {
  if (seen.has(id)) return;
  seen = new Set([...seen, id].slice(-MAX_SEEN));
  privatePrefs.set(SEEN, JSON.stringify([...seen]));
}
