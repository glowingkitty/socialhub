/**
 * The app's side of `met-default.ts`: reads the check-ins, the joined events, the saved spaces and
 * (only when location is already allowed, never prompting) the device position, and hands them to
 * the pure functions. The position is compared here and never stored or sent.
 */
import { checkinState, loadCheckins, timedEvents } from "./checkin-state";
import { backend, REAL_BACKEND } from "./backend";
import { demo, draftFromContact } from "./demo";
import { lockdownMayBeOn } from "./lockdown";
import { currentPosition, locationGranted } from "./places";
import { privatePrefs } from "./secure-store";
import { observable } from "./store";
import type { MeetingPlace } from "./types";
import {
  activePick, checkinKey, defaultMetPlace, encodeMetHint, endOfEvening, hintForOwnCode, linkMeetingPlace, parseMetHint, pickedFor, publicHint,
  type MetDefault, type OwnPick,
} from "./met-default";

/**
 * Lockdown (docs/specs/lockdown.md LD-5): no place is suggested, named in the own code or sent
 * along. The same until this device has read the account's switch.
 */
export const noMeetingPlace = () => lockdownMayBeOn();

const context = () => ({
  now: Date.now(), events: timedEvents(demo.events), spaces: demo.spaces,
  own: { event: checkinState.event, space: checkinState.space },
});

/* What you chose on the code screen ("You're meeting here"): sealed on this device, until the end of
 * the evening or until your check-in changes. */
const PICK_KEY = "socialhub-own-meeting";
/** Reactive: the card and the code follow a change at once. */
export const ownPick = observable({ rev: 0 });
function storedPick(): OwnPick | null {
  try { return JSON.parse(privatePrefs.get(PICK_KEY) ?? "null") as OwnPick | null; } catch { return null; }
}
const currentCheckin = () => (checkinState.loaded ? checkinKey(context().own, Date.now()) : null);
const currentPick = () => activePick(storedPick(), Date.now(), currentCheckin());

/** Choose where you are meeting; null: no place at all, also not the one the app would name. */
export function pickOwnMeeting(place: MeetingPlace | null) {
  const now = Date.now();
  // The date is the day someone connects, not the day of the choice.
  const pick: OwnPick = { place: place && linkMeetingPlace({ ...place, date: undefined }, demo.spaces), since: now, until: endOfEvening(now), checkin: currentCheckin() };
  privatePrefs.set(PICK_KEY, JSON.stringify(pick));
  ownPick.rev += 1;
}

/** The place you chose, for someone who scanned your code at `at`; null without a choice. */
export const pickedMeetingFor = (at: number): MeetingPlace | null => noMeetingPlace() ? null : pickedFor(storedPick(), at);

/**
 * What the code you show says: `met`, a public event or space (your choice, else your check-in or
 * the joined event on now), and `picked`, that you chose a place yourself. A chosen place that is
 * not public is never in the code: it follows end to end encrypted once you are connected.
 */
export async function ownCodeMet(): Promise<{ met: string | null; picked: boolean }> {
  if (noMeetingPlace()) return { met: null, picked: false };
  const pick = currentPick();
  // Never holds the QR up: the check-ins load in the background and the next rotation names them.
  if (!checkinState.loaded) void loadCheckins();
  if (pick) return { met: pick.place && encodeMetHint(publicHint(pick.place, demo.events, demo.spaces)), picked: !!pick.place };
  return { met: checkinState.loaded ? encodeMetHint(hintForOwnCode(context())) : null, picked: false };
}

/** "You're meeting here": your choice, else your check-in, else the joined event on now. No position. */
export function ownMeetingPlace(): MeetingPlace | null {
  void ownPick.rev;
  if (noMeetingPlace()) return null;
  const pick = currentPick();
  return pick ? pick.place : defaultMetPlace(context())?.place ?? null;
}

/**
 * The default "where we met" for a new contact: check-in, joined event on now, the scanned code's
 * event or space, then a saved space you are near. `code` is the `m` field of the scanned code. A
 * place the other person chose themselves (`picked`) wins over all of that, and so does your own
 * choice on the code screen over what the app would suggest.
 */
export async function resolveMetDefault(code?: string | null, picked = false): Promise<MetDefault | null> {
  if (noMeetingPlace()) return null;
  const hint = parseMetHint(code);
  const nowhere = { now: Date.now(), events: timedEvents(demo.events), spaces: demo.spaces, own: { event: null, space: null } };
  // Their place only; nothing when this device doesn't know it or it is not public (it follows encrypted).
  if (picked) return hint ? defaultMetPlace({ ...nowhere, events: nowhere.events.map((event) => ({ ...event, going: false, interested: false })), hint }) : null;
  if (!checkinState.loaded) await loadCheckins();
  const mine = currentPick();
  if (mine?.place) return { place: mine.place, reason: "picked" };
  const first = defaultMetPlace({ ...context(), hint });
  if (first && first.reason !== "near") return first;
  if (!(await locationGranted())) return first;
  try {
    const fix = await currentPosition({ enableHighAccuracy: false, timeout: 4000, maximumAge: 5 * 60_000 });
    return defaultMetPlace({ ...context(), hint, position: { latitude: fix.coords.latitude, longitude: fix.coords.longitude } });
  } catch {
    return first;
  }
}

let backfilled = false;
/**
 * Contacts whose met place is clearly one of SocialHub's spaces (same name and spot) get its link
 * stored once, so "Met at X" opens the space. Runs once per session; changes only the link.
 */
export async function backfillMetLinks(): Promise<number> {
  // The fixtures demo resolves the link on screen (met-default.ts `metTarget`); only accounts store it.
  if (!REAL_BACKEND || backfilled || !demo.spaces.length) return 0;
  backfilled = true;
  let changed = 0;
  for (const contact of [...demo.contacts]) {
    const place = contact.meetingPlace;
    if (!place || place.spaceId || place.eventId) continue;
    const linked = linkMeetingPlace(place, demo.spaces);
    if (!linked.spaceId) continue;
    try {
      await backend().contacts.save({ ...draftFromContact(contact), meetingPlace: linked }, contact.id);
      changed += 1;
    } catch {
      // Stays as it was; the link is found on screen by name and spot anyway.
    }
  }
  return changed;
}
