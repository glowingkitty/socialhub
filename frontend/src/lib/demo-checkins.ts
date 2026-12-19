/**
 * Check-ins for the demo (no account): kept in this browser, with sample people at the event and
 * one sample connection checked in at a saved space. Accounts use the core (backend/real.ts).
 */
import type { CheckinsBackend } from "./backend/types";
import { DEFAULT_SETTINGS, SPACE_MS, windowOpen, type CheckinSettings, type EventCheckin, type HerePerson, type PeerSpaceCheckin, type SpaceCheckin } from "./checkins";
import { demo } from "./demo";
import { privatePrefs } from "./secure-store";

const KEY = "socialhub-demo-checkins";
interface Stored { event: EventCheckin | null; space: SpaceCheckin | null; settings: CheckinSettings }

function read(): Stored {
  try {
    const raw = JSON.parse(privatePrefs.get(KEY) ?? "null") as Partial<Stored> | null;
    return { event: raw?.event ?? null, space: raw?.space ?? null, settings: { ...DEFAULT_SETTINGS, ...raw?.settings } };
  } catch {
    return { event: null, space: null, settings: { ...DEFAULT_SETTINGS } };
  }
}
function write(next: Stored) {
  privatePrefs.set(KEY, JSON.stringify(next));
}

/** Sample people at the event: two you've met, three others (one without a public profile). */
const HERE: { id: string; met: boolean }[] = [
  { id: "noah", met: false }, { id: "lena", met: true }, { id: "christopher", met: false },
  { id: "marco", met: true }, { id: "ellie", met: false },
];

/** A sample connection at a saved sample space (only shown because that space is saved here). */
export function demoPeerSpaceCheckins(now: number): Record<string, PeerSpaceCheckin> {
  return { lena: { s: "studio", u: now + 2 * 3600_000 }, amina: { s: "garden", u: now + 3600_000 } };
}

export const demoCheckins: CheckinsBackend = {
  async own() {
    const stored = read();
    const now = Date.now();
    return {
      event: stored.event && new Date(stored.event.endsAt).getTime() > now ? stored.event : null,
      space: stored.space && stored.space.until > now ? stored.space : null,
    };
  },
  async checkInEvent(event) {
    if (!windowOpen(event, Date.now())) throw new Error("409: checkin_closed");
    const endsAt = event.endsAt ?? new Date(new Date(event.startsAt!).getTime() + 3 * 3600_000).toISOString();
    const checkin = { eventId: event.id, endsAt };
    write({ ...read(), event: checkin });
    return checkin;
  },
  async checkOutEvent() {
    write({ ...read(), event: null });
  },
  async here() {
    const people: HerePerson[] = [];
    for (const { id, met } of HERE) {
      const person = demo.people.find((p) => p.id === id);
      if (person) people.push({ ...person, met });
    }
    return { people, count: people.length + 1 };
  },
  async checkInSpace(space, audience, notify) {
    const checkin = { spaceId: space.id, until: Date.now() + SPACE_MS, audience, notify };
    const stored = read();
    write({ ...stored, space: checkin, settings: { ...stored.settings, audience, notify, asked: true } });
    return checkin;
  },
  async checkOutSpace() {
    write({ ...read(), space: null });
  },
  async settings() {
    return read().settings;
  },
  async setSettings(change) {
    const stored = read();
    const settings = { ...stored.settings, ...change };
    write({ ...stored, settings });
    return settings;
  },
  async endAll() {
    write({ ...read(), event: null, space: null });
  },
};
