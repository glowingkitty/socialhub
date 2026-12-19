/**
 * Fresh faces on People (docs/specs/people-location.md "Discovery"): the base ranking (distance,
 * then shared interests) stays; on this device only, profiles the user has seen several times
 * without interacting sink a little inside their section, and 2–3 never-seen profiles from just
 * below the top join the top of the new-people list for the visit.
 *
 * - Only the "new people" sections (`circle-e:*` from circle-order.ts) are touched. Sections above
 *   them (In town now, "At <event> now") and everything below stay as they are.
 * - Stable inside a visit: the order is a pure function of the visit's seed and the impression
 *   log as it was when the visit began, and the mixed-in profiles are remembered for the visit
 *   (a late directory page or the cache → network update does not reshuffle). Fresh between
 *   visits: a new seed and the impressions of the last visit.
 * - Relevance stays: a profile is only pulled from the first `POOL` places below the top, and the
 *   penalty moves a seen-and-ignored profile at most `STEP * MAX_STEPS` places down.
 * - The impressions never leave the device: one AES-GCM sealed record in IndexedDB
 *   `socialhub-discovery-v1` (same sealing as the chat list), cleared with the device's data and
 *   when another account opens. The record also holds the visit count and the one-time filter tip.
 *
 * The Apple app mirrors this in `PeopleDiscovery.swift` with the same cases
 * (`frontend/tests/unit/people-discovery.spec.ts`, `PeopleDiscoveryTests.swift`).
 */
import { sealedRecord } from "./backend/chat-list-cache";
import { rank } from "./circles";
import { observable } from "./store";
import { relationOf } from "./circle-order";
import type { ListGroup } from "./list-groups";
import type { Person } from "./types";

export const DISCOVERY = {
  /** Impressions without an interaction after which a profile counts as "seen enough". */
  staleAfter: 3,
  /** Places a seen-enough profile sinks per impression beyond the limit (capped by `maxSteps`). */
  step: 8,
  maxSteps: 4,
  /** The top of the list a mixed-in profile is pulled to (positions 1, 3, 5 …) and the places below it they come from. */
  topWindow: 6,
  pool: 30,
  /** How many new people count as seen when a visit shows the list. */
  impressionWindow: 12,
  /** A new visit begins when People was out of sight this long. */
  visitGapMs: 30 * 60 * 1000,
  /** The filter tip appears from this visit on: after two visits that showed a list, on the third. */
  tipFromVisit: 3,
  maxEntries: 500,
  maxAgeMs: 90 * 24 * 3600 * 1000,
} as const;

export interface Impression {
  /** Visits that showed this person in the top of the new people. */
  seen: number;
  /** The user opened, followed or messaged them: never pushed down, never "new". */
  engaged: boolean;
  /** Last visit (ms since epoch), for pruning. */
  last: number;
}
export type ImpressionLog = Record<string, Impression>;
export type TipState = "pending" | "shown" | "dismissed";

export interface DiscoveryRecord {
  v: number;
  account: string;
  savedAt: string;
  visits: number;
  tip: TipState;
  people: ImpressionLog;
}

export const isUnseen = (entry: Impression | undefined) => !entry || (!entry.engaged && entry.seen === 0);
export const isWornOut = (entry: Impression | undefined) => !!entry && !entry.engaged && entry.seen >= DISCOVERY.staleAfter;
/** Places down for a profile seen too often without interaction. */
export function penaltyOf(entry: Impression | undefined): number {
  if (!isWornOut(entry)) return 0;
  return Math.min(entry!.seen - DISCOVERY.staleAfter + 1, DISCOVERY.maxSteps) * DISCOVERY.step;
}

const NEW_PEOPLE = "circle-e:";
export const isNewPeopleGroup = (key: string) => key.startsWith(NEW_PEOPLE);

export interface Freshened<T> {
  groups: ListGroup<T>[];
  /** The mixed-in profiles, to remember for the rest of the visit. */
  mix: string[];
}

/**
 * Apply the discovery rules to the arranged groups (`peopleDefaultGroups` output, before any
 * filler). `mix` is what this visit already mixed in (kept while those people are still listed).
 */
export function freshenNewPeople<T>(
  groups: ListGroup<T>[],
  personOf: (item: T) => Person,
  log: ImpressionLog,
  seed: string,
  mix: readonly string[] = [],
): Freshened<T> {
  const idOf = (item: T) => personOf(item).id;
  const isNew = (group: ListGroup<T>) => isNewPeopleGroup(group.key) && group.items.every((item) => relationOf(personOf(item)) === "other");
  // 1. Seen-enough profiles sink inside their section (stable: ties keep the base order).
  const sunk = groups.map((group) => !isNew(group) ? group : {
    ...group,
    items: group.items
      .map((item, index) => ({ item, index, at: index + penaltyOf(log[idOf(item)]) }))
      .sort((a, b) => a.at - b.at || a.index - b.index)
      .map(({ item }) => item),
  });
  const firstNew = sunk.findIndex(isNew);
  if (firstNew < 0) return { groups: sunk, mix: [] };
  const flat = sunk.filter(isNew).flatMap((group) => group.items);
  if (flat.length <= DISCOVERY.topWindow) return { groups: sunk, mix: [] };

  // 2. Never-seen profiles from just below the top: the ones already mixed in this visit first,
  //    then by the visit's seed.
  const count = 2 + (rank("mix", seed) % 2);
  const listed = new Set(flat.map(idOf));
  const kept = mix.filter((id) => listed.has(id) && isUnseen(log[id])).slice(0, count);
  const chosen = new Set(kept);
  const candidates = flat.slice(DISCOVERY.topWindow, DISCOVERY.topWindow + DISCOVERY.pool)
    .map(idOf)
    .filter((id) => isUnseen(log[id]) && !chosen.has(id))
    .sort((a, b) => rank(a, seed) - rank(b, seed) || a.localeCompare(b));
  for (const id of candidates) {
    if (chosen.size >= count) break;
    chosen.add(id);
  }
  const top = new Set(flat.slice(0, DISCOVERY.topWindow).map(idOf));
  const moving = flat.filter((item) => chosen.has(idOf(item)) && !top.has(idOf(item)));
  if (!moving.length) return { groups: sunk, mix: [...chosen] };

  // 3. They join the first new-people section at positions 1, 3, 5 (after its best match).
  const gone = new Set(moving.map(idOf));
  const arranged = sunk.map((group, index) => {
    const items = isNew(group) ? group.items.filter((item) => !gone.has(idOf(item))) : group.items;
    if (index !== firstNew) return { ...group, items };
    const merged = [...items];
    moving.forEach((item, n) => merged.splice(Math.min(1 + n * 2, merged.length), 0, item));
    return { ...group, items: merged };
  }).filter((group) => group.items.length);
  return { groups: arranged, mix: [...chosen] };
}

/** The new people a visit shows first (what counts as seen). */
export function shownNewPeople<T>(groups: ListGroup<T>[], personOf: (item: T) => Person): string[] {
  return groups.filter((group) => isNewPeopleGroup(group.key)).flatMap((group) => group.items)
    .slice(0, DISCOVERY.impressionWindow).map((item) => personOf(item).id);
}

/** One more visit saw these people. Returns the same log object, changed. */
export function recordImpressions(log: ImpressionLog, ids: readonly string[], now: number): ImpressionLog {
  for (const id of ids) {
    const entry = log[id] ?? { seen: 0, engaged: false, last: now };
    log[id] = { ...entry, seen: entry.engaged ? entry.seen : entry.seen + 1, last: now };
  }
  return pruneLog(log, now);
}

/** The user interacted with this person: they stop being pushed down. */
export function markEngaged(log: ImpressionLog, id: string, now: number): ImpressionLog {
  log[id] = { seen: log[id]?.seen ?? 0, engaged: true, last: now };
  return pruneLog(log, now);
}

/** Old and surplus entries leave (oldest first), so the record stays small. */
export function pruneLog(log: ImpressionLog, now: number): ImpressionLog {
  for (const [id, entry] of Object.entries(log)) if (now - entry.last > DISCOVERY.maxAgeMs) delete log[id];
  const ids = Object.keys(log);
  if (ids.length > DISCOVERY.maxEntries) {
    ids.sort((a, b) => log[a].last - log[b].last)
      .slice(0, ids.length - DISCOVERY.maxEntries)
      .forEach((id) => delete log[id]);
  }
  return log;
}

/** The one-time tip about the filter button: from the 3rd visit, never again once shown, and not for someone who already filters. */
export function tipDue(record: Pick<DiscoveryRecord, "visits" | "tip">, filtering: boolean): boolean {
  return record.tip === "pending" && record.visits >= DISCOVERY.tipFromVisit && !filtering;
}

export interface Visit {
  seed: string;
  lastActive: number;
  /** The impression log as it was when the visit began: the order uses this, never the live log. */
  log: ImpressionLog;
  mix: string[];
  counted: boolean;
  recorded: boolean;
}

/** The visit that goes on, or a new one when People was out of sight for `visitGapMs`. */
export function visitAt(previous: Visit | null, now: number, seed: string, log: ImpressionLog): Visit {
  if (previous && now - previous.lastActive <= DISCOVERY.visitGapMs) return { ...previous, lastActive: now };
  return { seed, lastActive: now, log: structuredClone(log), mix: [], counted: false, recorded: false };
}

// ---- The device's sealed record and the visit in this tab ----------------------------------------

export const DISCOVERY_DB = "socialhub-discovery-v1";
const store = sealedRecord<DiscoveryRecord>(DISCOVERY_DB, "socialhub-discovery", 1);

/** Reactive: pages re-render when `rev` changes. */
export const discovery = observable({ rev: 0, ready: false });
let account = "";
let record: DiscoveryRecord | null = null;
let visit: Visit | null = null;
let loading: Promise<void> | null = null;
let saving: ReturnType<typeof setTimeout> | undefined;
let generation = 0;

const blank = (who: string): DiscoveryRecord => ({ v: 1, account: who, savedAt: "", visits: 0, tip: "pending", people: {} });
const touch = () => { discovery.rev += 1; };

function scheduleSave() {
  clearTimeout(saving);
  const mine = generation;
  saving = setTimeout(() => {
    if (!record || mine !== generation) return;
    const { v: _v, savedAt: _savedAt, ...rest } = record;
    void store.save(rest).catch(() => {});
  }, 400);
}

/** Open this account's record (once); another account's is dropped. */
export function openDiscovery(who: string): Promise<void> {
  if (account === who && loading) return loading;
  account = who;
  generation += 1;
  record = null;
  visit = null;
  discovery.ready = false;
  const mine = generation;
  loading = store.load().then(async (saved) => {
    if (mine !== generation) return;
    if (saved && saved.account !== who) await store.clear().catch(() => {});
    record = saved && saved.account === who ? saved : blank(who);
    discovery.ready = true;
    touch();
  }, () => {
    if (mine !== generation) return;
    record = blank(who);
    discovery.ready = true;
    touch();
  });
  return loading;
}

/** Sign-out, account deletion: forget the record and the visit. */
export function forgetDiscovery() {
  clearTimeout(saving);
  generation += 1;
  record = null;
  visit = null;
  loading = null;
  account = "";
  discovery.ready = false;
  return store.clear().catch(() => {});
}

/** People is in view: the visit goes on or a new one begins (counted once, with the first list). */
export function enterPeople(now = Date.now(), seed = crypto.randomUUID()): Visit | null {
  if (!record) return null;
  const next = visitAt(visit, now, seed, record.people);
  if (visit && next.seed === visit.seed) visit.lastActive = now;
  else visit = next;
  return visit;
}
export const currentVisit = () => visit;
export const currentRecord = () => record;

/** Count the visit once, when the list first has something to show. */
export function countVisit() {
  if (!record || !visit || visit.counted) return;
  visit.counted = true;
  record.visits += 1;
  scheduleSave();
  touch();
}

/** Record what this visit showed (once per visit). */
export function recordShown(ids: readonly string[], now = Date.now()) {
  if (!record || !visit || visit.recorded || !ids.length) return;
  visit.recorded = true;
  recordImpressions(record.people, ids, now);
  scheduleSave();
}

export function recordEngaged(id: string, now = Date.now()) {
  if (!record) return;
  markEngaged(record.people, id, now);
  scheduleSave();
}

export function setTip(state: TipState) {
  if (!record || record.tip === state || (record.tip === "dismissed" && state !== "dismissed")) return;
  record.tip = state;
  scheduleSave();
  touch();
}

let tipSeed = "";
/**
 * Whether the tip shows now. It becomes due once (then it is "shown" for good, saved at once) and
 * stays up for the rest of that visit until dismissed or the filter button is used.
 */
export function tipVisible(filtering: boolean): boolean {
  if (!record || !visit?.counted) return false;
  if (record.tip === "shown") return tipSeed === visit.seed;
  if (!tipDue(record, filtering)) return false;
  tipSeed = visit.seed;
  queueMicrotask(() => setTip("shown"));
  return true;
}
