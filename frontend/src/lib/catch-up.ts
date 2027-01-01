/**
 * Catch-up nudges (docs/specs/catch-up-nudges.md), web side: the browser cannot schedule local
 * notifications, so the same on-device choice shows as one in-app suggestion at the top of Chats.
 * This is a port of the Apple logic (SocialHubKit `CatchUp.swift`): the same levels, thresholds,
 * cooldowns, order and synced state, so both pick the same person and share the choices
 * (nudged, "we're in touch", "don't suggest", on/off) through the encrypted `catch_up` setting.
 * Dates in the synced JSON are whole seconds since 1970.
 *
 *   Slot "contact": a SocialHub contact: (a) they wrote last and you never replied (3+ days),
 *   (b) someone you met whose chat has been quiet for 2+ weeks, (c) any contact quiet for 2+ weeks.
 *   Slot "imported": an imported contact (not on SocialHub) not nudged for 60 days.
 *
 * Web counterpart of apple/SocialHubKit/Tests/SocialHubKitTests/CatchUpTests.swift:
 * frontend/tests/unit/catch-up.spec.ts.
 */
import { privatePrefs } from "./secure-store";
import { t } from "./i18n";
import { messageTarget } from "./invite";
import { linkedProfileId } from "./private-messengers";
import { isUnanswered, waitingSinceOf } from "./reply-reminders";
import { observable } from "./store";
import type { Conversation, Person, SavedContact } from "./types";

export const CATCH_UP_KEY = "catch_up";
export const MAX_PER_WEEK = 2;
export const UNANSWERED_AFTER_DAYS = 3;
export const QUIET_AFTER_DAYS = 14;
export const IN_TOUCH_DAYS = 30;
export const NOT_NOW_DAYS = 14;
export const CONTACT_COOLDOWN_DAYS = 28;
export const IMPORTED_COOLDOWN_DAYS = 60;
export const LEASE_DAYS = 7;
const MAX_MARKS = 500;
const DAY = 86_400;
const DISTANT_PAST = -62_135_769_600;

export type Slot = "contact" | "imported";
/** 0 unanswered, 1 met and quiet, 2 quiet. */
export type Level = 0 | 1 | 2;
export type Action = "message" | "inTouch" | "notNow";

/** Seconds since 1970 (as in the synced JSON). */
export interface Mark { nudgedAt?: number; skipUntil?: number; never?: boolean; markedAt: number }
export interface CatchUpState {
  enabled: boolean;
  enabledAt: number;
  booker?: string;
  bookerSeen?: number;
  marks: Record<string, Mark>;
}

export const contactKey = (contactId: string) => `contact:${contactId}`;
export const newState = (): CatchUpState => ({ enabled: true, enabledAt: DISTANT_PAST, marks: {} });
const secs = (date: Date) => Math.floor(date.getTime() / 1000);

function update(state: CatchUpState, key: string, now: number, change: (mark: Mark) => void) {
  const mark: Mark = { ...(state.marks[key] ?? { markedAt: now }) };
  change(mark);
  mark.markedAt = now;
  state.marks[key] = mark;
}
export function setEnabled(state: CatchUpState, on: boolean, now: number) { state.enabled = on; state.enabledAt = now; }
export function noteNudged(state: CatchUpState, key: string, at: number, now: number) {
  update(state, key, now, (mark) => { mark.nudgedAt = Math.max(mark.nudgedAt ?? DISTANT_PAST, at); });
}
export function inTouch(state: CatchUpState, key: string, now: number) {
  update(state, key, now, (mark) => { mark.skipUntil = now + IN_TOUCH_DAYS * DAY; mark.nudgedAt = now; });
}
export function notNow(state: CatchUpState, key: string, now: number) {
  update(state, key, now, (mark) => { mark.skipUntil = now + NOT_NOW_DAYS * DAY; mark.nudgedAt = now; });
}
export function setNever(state: CatchUpState, key: string, never: boolean, now: number) {
  update(state, key, now, (mark) => { if (never) mark.never = true; else delete mark.never; });
}
export const isNever = (state: CatchUpState, key: string) => state.marks[key]?.never === true;

/** A copy to change. The app's state is observed (a Proxy), which structuredClone refuses. */
export const plain = (state: CatchUpState): CatchUpState => JSON.parse(JSON.stringify(state));

/** The state after a tap on an action (the same as Apple `CatchUp.apply`). */
export function apply(action: Action, key: string, state: CatchUpState, now: number): CatchUpState {
  const next = plain(state);
  if (action === "message") noteNudged(next, key, now, now);
  else if (action === "inTouch") inTouch(next, key, now);
  else notNow(next, key, now);
  return next;
}

/** Marks that no longer matter are dropped, so the record stays small. */
export function pruned(state: CatchUpState, now: number): CatchUpState {
  const old = now - 120 * DAY;
  let entries = Object.entries(state.marks).filter(([, mark]) =>
    mark.never === true || (mark.skipUntil ?? DISTANT_PAST) > now || (mark.nudgedAt ?? DISTANT_PAST) > old);
  if (entries.length > MAX_MARKS) {
    entries = entries.sort(([ak, a], [bk, b]) => (b.markedAt - a.markedAt) || (bk < ak ? -1 : bk > ak ? 1 : 0)).slice(0, MAX_MARKS);
  }
  return { ...state, marks: Object.fromEntries(entries) };
}

/** What two devices wrote, merged: newest mark per person, newest setting, newest booker lease. */
export function merged(a: CatchUpState, b: CatchUpState): CatchUpState {
  const settings = a.enabledAt >= b.enabledAt ? a : b;
  const aSeen = a.bookerSeen ?? DISTANT_PAST, bSeen = b.bookerSeen ?? DISTANT_PAST;
  const lease = aSeen !== bSeen ? (aSeen > bSeen ? a : b) : ((a.booker ?? "~") <= (b.booker ?? "~") ? a : b);
  const marks: Record<string, Mark> = {};
  for (const key of new Set([...Object.keys(a.marks), ...Object.keys(b.marks)])) {
    const x = a.marks[key], y = b.marks[key];
    if (x && y) {
      const winner = { ...(x.markedAt >= y.markedAt ? x : y) };
      const nudged = [x.nudgedAt, y.nudgedAt].filter((value): value is number => value !== undefined);
      if (nudged.length) winner.nudgedAt = Math.max(...nudged); else delete winner.nudgedAt;
      marks[key] = winner;
    } else marks[key] = { ...(x ?? y) };
  }
  const out: CatchUpState = { enabled: settings.enabled, enabledAt: Math.max(a.enabledAt, b.enabledAt), marks };
  if (lease.booker !== undefined) out.booker = lease.booker;
  if (lease.bookerSeen !== undefined) out.bookerSeen = lease.bookerSeen;
  return out;
}

/** Whether this device books, with the lease (the lease is refreshed at most once a day). */
export function claim(state: CatchUpState, device: string, now: number): { isBooker: boolean; state: CatchUpState; changed: boolean } {
  const seen = state.bookerSeen ?? DISTANT_PAST;
  if (state.booker === undefined || now - seen > LEASE_DAYS * DAY) {
    return { isBooker: true, state: { ...state, booker: device, bookerSeen: now }, changed: true };
  }
  if (state.booker === device) {
    if (now - seen > DAY) return { isBooker: true, state: { ...state, bookerSeen: now }, changed: true };
    return { isBooker: true, state, changed: false };
  }
  return { isBooker: false, state, changed: false };
}

/** The synced value; dates are whole seconds. */
export const toJSON = (state: CatchUpState) => plain(state);
export function fromPreferences(preferences: Record<string, unknown> | null | undefined): CatchUpState | null {
  const value = preferences?.[CATCH_UP_KEY] as Partial<CatchUpState> | null | undefined;
  if (!value || typeof value !== "object" || typeof value.enabled !== "boolean") return null;
  return { enabled: value.enabled, enabledAt: Number(value.enabledAt ?? DISTANT_PAST), marks: (value.marks ?? {}) as Record<string, Mark>,
    ...(typeof value.booker === "string" ? { booker: value.booker } : {}), ...(typeof value.bookerSeen === "number" ? { bookerSeen: value.bookerSeen } : {}) };
}

// MARK: Candidates

export interface Candidate {
  slot: Slot;
  level: Level | null;
  key: string;
  name: string;
  personId?: string;
  chatId?: string;
  contactId?: string;
  place?: string;
  metAt?: Date;
  /** Since when they wait for a reply (level 0), or the last activity (levels 1 and 2). */
  since?: Date;
}
export interface Occasion { key: string; day: Date }
export interface CatchUpInput {
  conversations: Conversation[];
  people: Person[];
  contacts: SavedContact[];
  state: CatchUpState;
  now: Date;
  meId?: string;
  occasions?: Occasion[];
  /** Where you met the chat's person (the app passes `chatMetAt`; the logic stays free of the demo store). */
  placeOf?: (chat: Conversation) => string | null;
}

/** FNV-1a 64-bit over UTF-8: the same on every device (Apple `CatchUp.spread`). */
export function spread(text: string): bigint {
  let hash = 0xcbf29ce484222325n;
  for (const byte of new TextEncoder().encode(text)) hash = ((hash ^ BigInt(byte)) * 0x100000001b3n) & 0xffffffffffffffffn;
  return hash;
}

const mondayOf = (date: Date) => {
  const day = new Date(date.getFullYear(), date.getMonth(), date.getDate());
  day.setDate(day.getDate() - ((day.getDay() + 6) % 7));
  return day;
};
const weeksBetween = (from: Date, to: Date) => Math.round((to.getTime() - from.getTime()) / (7 * DAY * 1000));

/** Week 1 holds January 1st, weeks start on Monday (the Apple calendar's rule). */
export function weekKey(date: Date): string {
  const monday = mondayOf(date);
  const sunday = new Date(monday.getFullYear(), monday.getMonth(), monday.getDate() + 6);
  const year = sunday.getFullYear() > monday.getFullYear() ? sunday.getFullYear() : monday.getFullYear();
  const first = mondayOf(new Date(year, 0, 1));
  return `${year}-${weeksBetween(first, monday) + 1}`;
}
const sameDay = (a: Date, b: Date) => a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();

function allowed(key: string, state: CatchUpState, now: Date, cooldownDays: number): boolean {
  const mark = state.marks[key];
  if (!mark) return true;
  if (mark.never === true) return false;
  const at = secs(now);
  if (mark.skipUntil !== undefined && mark.skipUntil > at) return false;
  if (mark.nudgedAt !== undefined && at - mark.nudgedAt < cooldownDays * DAY) return false;
  return true;
}

const firstName = (name: string) => name.trim().split(/\s+/)[0] ?? "";
const personName = (person: Person) => firstName(person.privateName ? person.privateName : person.name);
const isMutedAt = (chat: Conversation, now: Date) =>
  !!chat.mutedUntil && (chat.mutedUntil === "always" || new Date(chat.mutedUntil).getTime() > now.getTime());

function activity(chat: Conversation): Date | null {
  for (let index = chat.messages.length - 1; index >= 0; index--) {
    const message = chat.messages[index];
    if (!message.system && message.sentAt) return new Date(message.sentAt);
  }
  return null;
}

function meetingDate(value: string | undefined): Date | null {
  if (!value) return null;
  if (value.length === 10) {
    const [year, month, day] = value.split("-").map(Number);
    return year && month && day ? new Date(year, month - 1, day) : null;
  }
  if (value.length < 10) return null;
  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

/** Eligible SocialHub contacts, best first. */
export function contactCandidates(input: CatchUpInput, at: Date = input.now): Candidate[] {
  const now = input.now.getTime();
  const byId = new Map<string, Person>();
  for (const person of input.people) if (!byId.has(person.id)) byId.set(person.id, person);
  const best = new Map<string, Candidate>();
  for (const chat of input.conversations) {
    if (chat.group || chat.request || chat.personIds.length !== 1 || chat.archived || isMutedAt(chat, input.now)) continue;
    const personId = chat.personIds[0];
    const person = byId.get(personId);
    if (personId === (input.meId ?? "me") || !person || person.dummy) continue;
    if (!allowed(personId, input.state, input.now, CONTACT_COOLDOWN_DAYS)) continue;
    if ((input.occasions ?? []).some((o) => o.key === personId && sameDay(o.day, at))) continue;
    let level: Level | null = null;
    let since: Date | null = null;
    if (isUnanswered(chat)) {
      const iso = waitingSinceOf(chat);
      const date = iso ? new Date(iso) : null;
      if (date && !Number.isNaN(date.getTime())) {
        since = date;
        if (now - date.getTime() >= UNANSWERED_AFTER_DAYS * DAY * 1000) level = 0;
      }
    }
    if (level === null) {
      const last = activity(chat) ?? since;
      if (last && now - last.getTime() >= QUIET_AFTER_DAYS * DAY * 1000) {
        level = person.connected ? 1 : 2;
        since = last;
      }
    }
    if (level === null) continue;
    const candidate: Candidate = { slot: "contact", level, key: personId, name: personName(person), personId, chatId: chat.id };
    if (since) candidate.since = since;
    if (person.connected) {
      const place = input.placeOf?.(chat);
      if (place) candidate.place = place;
      const met = meetingDate(person.meetingPlace?.date);
      if (met) candidate.metAt = met;
    }
    const old = best.get(personId);
    if (old && old.level !== null && old.level <= level) continue;
    best.set(personId, candidate);
  }
  // Home's order (crates/socialhub-home/src/catch_up.rs; Marco, 1 Jan 2027): a forgotten reply, then
  // close friends, people met in person, other contacts; the longest quiet first.
  const closeness = (c: Candidate) => { const person = byId.get(c.key); return person?.connected && person.closeFriend ? 0 : person?.connected ? 1 : 2; };
  return [...best.values()].sort((x, y) => Number(x.level !== 0) - Number(y.level !== 0) || closeness(x) - closeness(y)
    || (x.since?.getTime() ?? 0) - (y.since?.getTime() ?? 0) || (x.key < y.key ? -1 : 1));
}

export const wasImported = (contact: SavedContact) => contact.imported ?? (!!contact.importSource || !!contact.notMet);

/** Eligible imported contacts: never nudged first, then the longest ago. */
export function importedCandidates(input: CatchUpInput, at: Date = input.now): Candidate[] {
  const week = weekKey(at);
  const out: Candidate[] = [];
  for (const contact of input.contacts) {
    const key = contactKey(contact.id);
    if (!wasImported(contact) || linkedProfileId(contact) || contact.accounts?.some((a) => a.kind === "socialhub-peer")) continue;
    if (!messageTarget(contact)) continue;
    if (!allowed(key, input.state, input.now, IMPORTED_COOLDOWN_DAYS)) continue;
    if ((input.occasions ?? []).some((o) => o.key === key && sameDay(o.day, at))) continue;
    out.push({ slot: "imported", level: null, key, name: firstName(contact.name || contact.phone || ""), contactId: contact.id });
  }
  const order = (c: Candidate): [number, bigint] => [input.state.marks[c.key]?.nudgedAt ?? DISTANT_PAST, spread(`${week}|${c.key}`)];
  return out.sort((x, y) => {
    const a = order(x), b = order(y);
    return a[0] !== b[0] ? a[0] - b[0] : a[1] < b[1] ? -1 : a[1] > b[1] ? 1 : 0;
  });
}

/** How many nudges were shown in the calendar week of `date`. */
export function nudgesInWeek(date: Date, state: CatchUpState): number {
  const monday = mondayOf(date).getTime();
  return Object.values(state.marks).filter((mark) => mark.nudgedAt !== undefined && mondayOf(new Date(mark.nudgedAt * 1000)).getTime() === monday).length;
}

/**
 * The one suggestion to show in Chats: the top contact, but on Saturday and Sunday the top
 * imported contact first. Nothing when the setting is off, the week's two nudges are used, or
 * nobody qualifies.
 */
export function inAppSuggestion(input: CatchUpInput): Candidate | null {
  if (!input.state.enabled || nudgesInWeek(input.now, input.state) >= MAX_PER_WEEK) return null;
  const weekend = input.now.getDay() === 6 || input.now.getDay() === 0;
  const contact = contactCandidates(input)[0] ?? null;
  const imported = importedCandidates(input)[0] ?? null;
  return weekend ? imported ?? contact : contact ?? null;
}

// MARK: Words

export function ago(date: Date, now: Date): string {
  const days = Math.max(0, Math.floor((now.getTime() - date.getTime()) / (DAY * 1000)));
  if (days === 0) return t("notifications.agoToday");
  if (days === 1) return t("notifications.agoYesterday");
  if (days < 7) return t("notifications.agoDays", { count: days });
  if (days < 14) return t("notifications.agoLastWeek");
  if (days < 30) return t("notifications.agoWeeks", { count: Math.floor(days / 7) });
  if (days < 60) return t("notifications.agoLastMonth");
  if (days < 365) return t("notifications.agoMonths", { count: Math.floor(days / 30) });
  return t("notifications.agoOverYear");
}

export function span(date: Date, now: Date): string {
  const days = Math.max(0, Math.floor((now.getTime() - date.getTime()) / (DAY * 1000)));
  if (days < 14) return t("notifications.spanDays", { count: Math.max(days, 1) });
  if (days < 30) return t("notifications.spanWeeks", { count: Math.floor(days / 7) });
  if (days < 60) return t("notifications.spanMonth");
  if (days < 365) return t("notifications.spanMonths", { count: Math.floor(days / 30) });
  return t("notifications.spanOverYear");
}

export function copy(pick: Candidate, now: Date): { title: string; body: string } {
  const name = pick.name;
  const title = name ? t("notifications.catchUpNotifTitle", { name }) : t("notifications.catchUpNotifTitleAnon");
  const quiet = span(pick.since ?? new Date(now.getTime() - QUIET_AFTER_DAYS * DAY * 1000), now);
  if (pick.slot === "imported") return { title, body: t("notifications.catchUpImported", { name }) };
  if (pick.level === 0) {
    const when = pick.since ? ago(pick.since, now) : t("notifications.agoLastWeek");
    return { title, body: name ? t("notifications.catchUpReply", { name, when }) : t("notifications.catchUpReplyAnon", { when }) };
  }
  if (pick.level === 1) {
    if (pick.metAt) {
      const when = ago(pick.metAt, now);
      return { title, body: pick.place ? t("notifications.catchUpMetAt", { name, place: pick.place, when }) : t("notifications.catchUpMet", { name, when }) };
    }
    return { title, body: pick.place ? t("notifications.catchUpMetQuietAt", { name, place: pick.place, span: quiet }) : t("notifications.catchUpMetQuiet", { name, span: quiet }) };
  }
  return { title, body: t("notifications.catchUpQuiet", { name, span: quiet }) };
}

// MARK: This browser's state

const STORE_KEY = "socialhub-catch-up-state";
function load(): CatchUpState {
  try {
    const saved = JSON.parse(privatePrefs.get(STORE_KEY) || "null");
    return fromPreferences({ [CATCH_UP_KEY]: saved }) ?? newState();
  } catch {
    return newState();
  }
}
export const catchUp = observable({ state: typeof window === "undefined" ? newState() : load() });

function persist() {
  try {
    privatePrefs.set(STORE_KEY, JSON.stringify(catchUp.state));
  } catch {
    /* This visit only. */
  }
}
/** Save the choice here at once and, for accounts, to their other devices (best effort). */
export function commitCatchUp(next: CatchUpState) {
  catchUp.state = next;
  persist();
  const value = toJSON(pruned(next, secs(new Date())));
  void import("./backend").then(({ backend }) => backend().preferences?.set(CATCH_UP_KEY, value)).catch(() => {});
}
export function setCatchUpEnabled(on: boolean) {
  const next = plain(catchUp.state);
  setEnabled(next, on, secs(new Date()));
  commitCatchUp(next);
}
export function setCatchUpNever(key: string, never: boolean) {
  const next = plain(catchUp.state);
  setNever(next, key, never, secs(new Date()));
  commitCatchUp(next);
}
export function applyCatchUp(action: Action, key: string) {
  commitCatchUp(apply(action, key, catchUp.state, secs(new Date())));
}
/** After signing in or on opening Chats: the account's choices from the other devices, merged. */
export async function syncCatchUp() {
  const { backend } = await import("./backend");
  const prefs = await backend().preferences?.get().catch(() => null);
  const remote = fromPreferences(prefs);
  if (!remote) return;
  const next = merged(catchUp.state, remote);
  if (JSON.stringify(next) !== JSON.stringify(catchUp.state)) { catchUp.state = next; persist(); }
}
