/**
 * The app's side of `met-default.ts`: reads the check-ins, the joined events, the saved spaces and
 * (only when location is already allowed, never prompting) the device position, and hands them to
 * the pure functions. The position is compared here and never stored or sent.
 */
import { checkinState, loadCheckins, timedEvents } from "./checkin-state";
import { backend, REAL_BACKEND } from "./backend";
import { demo, draftFromContact } from "./demo";
import { currentPosition, locationGranted } from "./places";
import type { MeetingPlace } from "./types";
import { defaultMetPlace, encodeMetHint, hintForOwnCode, linkMeetingPlace, parseMetHint, type MetDefault } from "./met-default";

const context = () => ({
  now: Date.now(), events: timedEvents(demo.events), spaces: demo.spaces,
  own: { event: checkinState.event, space: checkinState.space },
});

/** What the code you show names (where you are checked in, else the joined event on now), or null. */
export async function ownCodeMetHint(): Promise<string | null> {
  // Never holds the QR up: the check-ins load in the background and the next rotation names them.
  if (!checkinState.loaded) { void loadCheckins(); return null; }
  return encodeMetHint(hintForOwnCode(context()));
}

/** Where this device knows you are, for "You're meeting here": your check-in, else the joined event on now. No position. */
export const ownMeetingPlace = (): MeetingPlace | null => defaultMetPlace(context())?.place ?? null;

/**
 * The default "where we met" for a new contact: check-in, joined event on now, the scanned code's
 * event or space, then a saved space you are near. `code` is the `m` field of the scanned code.
 */
export async function resolveMetDefault(code?: string | null): Promise<MetDefault | null> {
  if (!checkinState.loaded) await loadCheckins();
  const hint = parseMetHint(code);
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
