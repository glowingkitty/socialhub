/**
 * Check-in state for People (docs/specs/check-ins.md): the own check-ins, the settings, who is here
 * and which banner shows. The position used for "near a saved space" stays in this tab: it is
 * read only when the person turned the suggestion on AND already allowed location for the site,
 * compared here, and never stored or sent.
 */
import { backend, REAL_BACKEND } from "./backend";
import {
  bannerFor, checkinTarget, DEFAULT_SETTINGS, dismissDay, orderHere, visibleSpaceCheckins,
  type Banner, type CheckinAudience, type CheckinSettings, type EventCheckin, type HerePerson, type SpaceCheckin,
} from "./checkins";
import { demoPeerSpaceCheckins } from "./demo-checkins";
import { demo, notify } from "./demo";
import { t } from "./i18n";
import { ownMatchKeys, sharedCount } from "./interests";
import { observable } from "./store";
import type { EventItem, SpaceItem } from "./types";
import { eventDate } from "./list-groups";
import { privatePrefs } from "./secure-store";

const DISMISS_KEY = "socialhub-checkin-dismissed";

export const checkinState = observable({
  loaded: false,
  settings: { ...DEFAULT_SETTINGS } as CheckinSettings,
  event: null as EventCheckin | null,
  space: null as SpaceCheckin | null,
  here: null as { eventId: string; people: HerePerson[]; count: number } | null,
  /** "Not now" ids for today. */
  dismissed: [] as string[],
  /** The position for "near a saved space" (this tab only). */
  near: null as { latitude: number; longitude: number } | null,
  busy: false,
});

function readDismissed(now: number): string[] {
  try {
    const raw = JSON.parse(privatePrefs.get(DISMISS_KEY) ?? "null") as { day: string; ids: string[] } | null;
    return raw?.day === dismissDay(now) ? raw.ids : [];
  } catch {
    return [];
  }
}

const api = () => backend().checkins;

/** Loads the own check-ins and settings (People calls it when it shows). */
export async function loadCheckins() {
  const checkins = api();
  if (!checkins) return;
  checkinState.dismissed = readDismissed(Date.now());
  try {
    const [own, settings] = await Promise.all([checkins.own(), checkins.settings()]);
    checkinState.event = own.event;
    checkinState.space = own.space;
    checkinState.settings = settings;
    checkinState.loaded = true;
    // Demo: connections checked in at saved spaces appear once you use check-ins (suggestions near
    // saved spaces on, or checked in yourself), so the default People screen stays as it was.
    if (!REAL_BACKEND && !demo.peerSpaceCheckins && (settings.nearby || own.space))
      demo.peerSpaceCheckins = demoPeerSpaceCheckins(Date.now());
    if (own.event) await refreshHere();
    void locateIfAllowed();
  } catch {
    // Guests and signed-out visitors can't check in: nothing shows.
  }
}

/** Who else is here, while checked in to an event. */
export async function refreshHere() {
  const checkins = api();
  const event = checkinState.event;
  if (!checkins || !event) { checkinState.here = null; return; }
  try {
    const here = await checkins.here(event.eventId);
    checkinState.here = { eventId: event.eventId, ...here };
  } catch {
    checkinState.here = null;
  }
}

/** Only with the suggestion on and location already allowed: never asks for it here. */
async function locateIfAllowed() {
  if (!checkinState.settings.enabled || !checkinState.settings.nearby || typeof navigator === "undefined" || !navigator.geolocation) return;
  try {
    const status = await navigator.permissions?.query({ name: "geolocation" as PermissionName });
    if (status?.state !== "granted") return;
  } catch {
    return;
  }
  navigator.geolocation.getCurrentPosition(
    ({ coords }) => { checkinState.near = { latitude: coords.latitude, longitude: coords.longitude }; },
    () => {},
    { maximumAge: 5 * 60_000, timeout: 10_000 },
  );
}

/**
 * Sample events carry only a label ("Fri, Oct 23", "18:00–21:00"): give them times in the demo
 * year so the window applies to them too. Real events already have `startsAt`/`endsAt`.
 */
export function timedEvents(events: EventItem[]): EventItem[] {
  return events.map((event) => {
    if (event.startsAt) return event;
    const start = eventDate(event.date ?? "", event.time ?? "");
    if (!start) return event;
    const end = /[–-]\s*(\d{1,2}):(\d{2})/.exec(event.time ?? "");
    const until = end ? new Date(start.getFullYear(), start.getMonth(), start.getDate(), Number(end[1]), Number(end[2])) : null;
    return { ...event, startsAt: start.toISOString(), ...(until && until > start ? { endsAt: until.toISOString() } : {}) };
  });
}

/** The banner for People now. */
export function currentBanner(events: EventItem[], spaces: SpaceItem[], now = Date.now()): Banner | null {
  if (!checkinState.loaded) return null;
  return bannerFor({
    settings: checkinState.settings, events: timedEvents(events), spaces, now,
    own: { event: checkinState.event, space: checkinState.space },
    near: checkinState.near, dismissed: checkinState.dismissed,
  });
}

export function dismissCheckin(id: string) {
  const now = Date.now();
  const ids = [...new Set([...readDismissed(now), id])];
  privatePrefs.set(DISMISS_KEY, JSON.stringify({ day: dismissDay(now), ids }));
  checkinState.dismissed = ids;
}

async function run(action: () => Promise<void>) {
  if (checkinState.busy) return;
  checkinState.busy = true;
  try {
    await action();
  } finally {
    checkinState.busy = false;
  }
}

export function checkInEvent(event: EventItem, events: EventItem[]) {
  const target = checkinTarget(timedEvents([event])[0], timedEvents(events));
  return run(async () => {
    try {
      checkinState.event = await api()!.checkInEvent(target);
      checkinState.space = null;
      notify(t("checkins.checkedIn", { place: target.title }));
      await refreshHere();
    } catch (error) {
      notify(String(error).includes("checkin_closed") ? t("checkins.closed") : t("checkins.failed"));
      throw error;
    }
  });
}

export function checkOutEvent() {
  return run(async () => {
    const event = checkinState.event;
    if (!event) return;
    await api()!.checkOutEvent(event.eventId);
    checkinState.event = null;
    checkinState.here = null;
    notify(t("checkins.checkedOut"));
  });
}

export function checkInSpace(space: SpaceItem, audience: CheckinAudience, notifyPeople: boolean) {
  return run(async () => {
    try {
      checkinState.space = await api()!.checkInSpace(space, audience, notifyPeople);
      checkinState.settings = { ...checkinState.settings, audience, notify: notifyPeople, asked: true };
      notify(t("checkins.checkedIn", { place: space.title }));
    } catch (error) {
      notify(t("checkins.failed"));
      throw error;
    }
  });
}

export function checkOutSpace() {
  return run(async () => {
    await api()!.checkOutSpace();
    checkinState.space = null;
    notify(t("checkins.checkedOut"));
  });
}

export async function setCheckinSettings(change: Partial<CheckinSettings>) {
  const checkins = api();
  if (!checkins) return;
  checkinState.settings = { ...checkinState.settings, ...change };
  checkinState.settings = await checkins.setSettings(change);
  if (!REAL_BACKEND && change.nearby && !demo.peerSpaceCheckins) demo.peerSpaceCheckins = demoPeerSpaceCheckins(Date.now());
  if (change.nearby || change.enabled) void locateIfAllowed();
}

/**
 * Switching to another account (or adding one): only the active account can be checked in, so
 * the outgoing account's check-ins end here, with its own session. The multi-account
 * "leave container" hook (accounts.ts `onLeaveContainer`) calls this.
 */
export async function endCheckinsForAccountSwitch() {
  try {
    await api()?.endAll();
  } catch {
    // Offline: the event check-in still ends with the event, the space one after 3 hours.
  }
  checkinState.event = null;
  checkinState.space = null;
  checkinState.here = null;
}

/** "At 40C3 now": met first, then shared interests (compared on this device). */
export function orderedHere(people: HerePerson[]): HerePerson[] {
  const mine = ownMatchKeys(demo.me);
  return orderHere(people, (person) => sharedCount(person, mine, person.met));
}

/** Received space check-ins to show, by space: only spaces saved here. */
export function shownSpaceCheckins(spaces: SpaceItem[], now = Date.now()) {
  const saved = new Set(spaces.filter((space) => space.saved).map((space) => space.id));
  return visibleSpaceCheckins(demo.peerSpaceCheckins ?? {}, saved, checkinState.settings.muted, now);
}
