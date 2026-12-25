/**
 * The public People directory (docs/specs/message-requests.md): every signed-up account with a
 * public profile, nearest city first. Pages load lazily; the last pages are cached in this
 * browser so People shows them at once. Only public fields arrive here (public username and
 * display name, public city, distance in km, public picture and background), never anyone's
 * precise location.
 *
 * Signed-in viewers get the entries as ordinary account people (`acct:` ids, so their profile
 * page, Follow and Message work); guests and signed-out visitors as public-preview people.
 */
import { privatePrefs } from "./secure-store";
import { API_URL } from "./backend/mode";
import { publicPhotoUrl } from "./backend/public-posts";
import { isBlocked } from "./blocks";
import { demo } from "./demo";
import { rememberIdentityKey } from "./generated-avatar";
import { fromWire } from "./interests";
import type { PeopleFilterProfile } from "./people-filters";
import { knownCity } from "./places";
import { cropFromWire, type WireCrop } from "./profile-backgrounds";
import { observable } from "./store";
import type { GeoPoint, Person } from "./types";

export const ACCOUNT_PREFIX = "acct:";
export interface DirectoryEntry {
  id: string;
  username: string;
  name: string;
  city: string | null;
  distance_km: number | null;
  photo_version: number | null;
  background_version: number | null;
  background_crop: WireCrop | null;
  message_requests: boolean;
  filter_profile?: PeopleFilterProfile | null;
  interests?: Parameters<typeof fromWire>[0];
  signing_public_key?: string;
  /** Only when one person is fetched (`/public/people/{id}`): public "about me" and links. */
  about?: string | null;
  links?: import("./backend/types").PublicLink[];
  /** …and the About me story's public items. */
  story?: import("./about-story").WireStoryItem[];
}
export interface DirectoryPage { people: DirectoryEntry[]; next_offset: number | null }
export type DirectoryFetch = (near: string | undefined, offset: number) => Promise<DirectoryPage>;
export type DirectoryMode = "account" | "public";

/** One person's public profile (signed-out visitors and guests: no session). */
export async function publicPersonFetch(id: string): Promise<DirectoryEntry> {
  const response = await fetch(`${API_URL}/public/people/${encodeURIComponent(id)}`);
  if (!response.ok) throw new Error(`directory_${response.status}`);
  return await response.json() as DirectoryEntry;
}

/**
 * Fill in a listed person's public "about me" and public links (not in the directory pages).
 * Accounts ask through the core; everyone else the public endpoint. Failures leave the profile.
 */
export async function loadPublicDetails(person: Person, fetchOne?: (id: string) => Promise<DirectoryEntry>) {
  if (!person.id.startsWith(ACCOUNT_PREFIX)) return;
  try {
    const entry = await (fetchOne ?? publicPersonFetch)(person.id.slice(ACCOUNT_PREFIX.length));
    // Listed: the profile is public, so it can be shared (lib/profile-share.ts).
    person.publicDirectory = true;
    person.filterProfile = entry.filter_profile ?? { city: entry.city ?? undefined };
    person.interests = fromWire(entry.interests);
    person.publicAbout = entry.about ?? undefined;
    person.publicLinks = entry.links ?? [];
    person.publicStory = entry.story ?? [];
  } catch {
    // Not listed (hidden, blocked) or offline: nothing more to show.
  }
}

/** Signed-out visitors and guests: the public endpoint, no session. */
export const publicDirectoryFetch: DirectoryFetch = async (near, offset) => {
  const query = new URLSearchParams({ offset: String(offset) });
  if (near) query.set("near", near);
  const response = await fetch(`${API_URL}/public/people?${query}`);
  if (!response.ok) throw new Error(`directory_${response.status}`);
  return await response.json() as DirectoryPage;
};

/** The viewer's city centre as the server takes it: one decimal (about 10 km), never more. */
export function nearOf(city: string | undefined | null, point?: GeoPoint | null): string | undefined {
  const centre = point ?? knownCity(city);
  return centre ? `${centre.latitude.toFixed(1)},${centre.longitude.toFixed(1)}` : undefined;
}

/** The signed-in viewer's own public name and city (Edit profile); its centre sorts People. */
export const ownPublic = observable({ name: null as string | null, city: null as string | null, point: null as GeoPoint | null,
  about: null as string | null, links: [] as import("./backend/types").PublicLink[], loaded: false });
const OWN_POINT = "socialhub-own-point-v1";
let directoryAccount: string | null = null;
/** The signed-in account whose list is shown (part of the cache key); restores its last city. */
/** The signed-in account the lists belong to (null: none, or the demo). */
export const directoryAccountId = () => directoryAccount;
export function setDirectoryAccount(id: string | null) {
  directoryAccount = id;
  if (!id || ownPublic.loaded || ownPublic.point) return;
  try {
    const saved = JSON.parse(privatePrefs.get(OWN_POINT) ?? "null")?.[id];
    if (saved?.point && Number.isFinite(saved.point.latitude) && Number.isFinite(saved.point.longitude)) {
      ownPublic.point = saved.point;
      if (typeof saved.city === "string" && !ownPublic.city) ownPublic.city = saved.city;
    }
  } catch {
  }
}
function rememberOwnPoint() {
  if (!directoryAccount) return;
  try {
    const all = JSON.parse(privatePrefs.get(OWN_POINT) ?? "null") ?? {};
    const next = { ...all, [directoryAccount]: { city: ownPublic.city, point: ownPublic.point } };
    privatePrefs.set(OWN_POINT, JSON.stringify(next));
  } catch {
  }
}
export function applyPublicProfile(fields: { filter_profile?: PeopleFilterProfile | null; name: string | null; city: string | null; city_point: [number, number] | null; about?: string | null; links?: import("./backend/types").PublicLink[]; story?: import("./about-story").WireStoryItem[] }) {
  demo.me.filterProfile = { city: fields.city ?? undefined, ...fields.filter_profile };
  ownPublic.name = fields.name;
  ownPublic.city = fields.city;
  if (fields.about !== undefined) ownPublic.about = fields.about;
  if (fields.links !== undefined) ownPublic.links = fields.links;
  demo.me.publicAbout = ownPublic.about ?? undefined;
  demo.me.publicLinks = ownPublic.links;
  if (fields.story !== undefined) demo.me.publicStory = fields.story;
  ownPublic.point = fields.city_point ? { latitude: fields.city_point[0], longitude: fields.city_point[1] } : null;
  ownPublic.loaded = true;
  // People orders around this city (lib/circles.ts circleContext).
  if (fields.city || directoryAccount) demo.me.homeCity = fields.city ?? "";
}

/** The city everyone sees on your public profile: the public city, else one saved for the People filters. */
export const ownShownCity = () => ownPublic.city || demo.me.filterProfile?.city || "";

export const directory = observable({
  key: "",
  mode: "public" as DirectoryMode,
  entries: [] as DirectoryEntry[],
  /** The next page's offset; null when every page is here. */
  next: 0 as number | null,
  loading: false,
  failed: false,
});

const CACHE = "socialhub-directory-v1";
const CACHE_MS = 24 * 3600_000;
function cached(key: string): Pick<typeof directory, "entries" | "next"> | null {
  try {
    const saved = JSON.parse(localStorage.getItem(CACHE) ?? "null");
    if (saved?.key !== key || Date.now() - saved.at > CACHE_MS || !Array.isArray(saved.entries)) return null;
    return { entries: saved.entries, next: saved.next ?? null };
  } catch {
    return null;
  }
}
function remember() {
  if (directory.mode === "account" && !directoryAccount) return;
  try {
    localStorage.setItem(CACHE, JSON.stringify({ key: directory.key, at: Date.now(), entries: directory.entries.slice(0, 96), next: directory.entries.length > 96 ? 96 : directory.next }));
  } catch { /* this visit only */ }
}
export function forgetDirectory() {
  try { localStorage.removeItem(CACHE); } catch { /* nothing stored */ }
  Object.assign(directory, { key: "", entries: [], next: 0, loading: false, failed: false });
}

let pending: Promise<void> | undefined;
/**
 * Load the first page for this viewer (`key` = mode and city; a new key starts over, showing
 * the cached pages first) or, with `more`, the next page.
 */
export function loadDirectory(fetchPage: DirectoryFetch, mode: DirectoryMode, near: string | undefined, more = false): Promise<void> {
  const key = `${mode}:${mode === "account" ? directoryAccount ?? "" : ""}:${near ?? ""}`;
  if (key !== directory.key) {
    const saved = cached(key);
    Object.assign(directory, { key, mode, entries: saved?.entries ?? [], next: saved ? saved.next : 0, failed: false });
    register(directory.entries, mode);
    more = false;
  } else if (more && (directory.next === null || directory.loading)) {
    return pending ?? Promise.resolve();
  } else if (!more && pending) {
    return pending;
  }
  const offset = more ? directory.next ?? 0 : 0;
  directory.loading = true;
  const run = fetchPage(near, offset).then((page) => {
    if (directory.key !== key) return;
    const fresh = page.people.filter((entry) => typeof entry?.id === "string");
    if (more) {
      const seen = new Set(directory.entries.map(({ id }) => id));
      directory.entries = [...directory.entries, ...fresh.filter(({ id }) => !seen.has(id))];
    } else {
      // A refresh of the first page keeps further cached pages only if it changed nothing.
      // Revalidate in place: a person already shown keeps their position and only their data is
      // replaced; new people follow after; people missing from the fresh page's range are dropped.
      const freshById = new Map(fresh.map((entry) => [entry.id, entry]));
      const have = new Set(directory.entries.map(({ id }) => id));
      const kept = directory.entries.flatMap((entry, index) => {
        const update = freshById.get(entry.id);
        if (update) return [update];
        return index < fresh.length ? [] : [entry];
      });
      const hadTail = directory.entries.length > fresh.length;
      directory.entries = [...kept, ...fresh.filter(({ id }) => !have.has(id))];
      if (!hadTail || directory.next === 0) directory.next = page.next_offset;
    }
    if (more) directory.next = page.next_offset;
    register(fresh, mode);
    directory.failed = false;
    remember();
  }, () => {
    if (directory.key === key) directory.failed = true;
  }).finally(() => {
    if (directory.key === key) directory.loading = false;
    pending = undefined;
  });
  pending = run;
  return run;
}

function backgroundOf(entry: DirectoryEntry) {
  if (entry.background_version == null) return null;
  const url = (size: string) => `${API_URL}/people/${encodeURIComponent(entry.id)}/profile-background?size=${size}&v=${entry.background_version}`;
  return { card: url("card"), header: url("header"), crop: cropFromWire(entry.background_crop) };
}

/**
 * The entry as a person for People. Accounts: merged into `demo.people` (an existing entry, say
 * someone you follow, keeps its relationship). Public mode: registered for the public profile
 * panel.
 */
export function directoryPerson(entry: DirectoryEntry, mode: DirectoryMode): Person {
  const id = idOf(entry);
  rememberIdentityKey(id, entry.signing_public_key);
  const fields = {
    name: entry.name || entry.username,
    filterProfile: { city: entry.city ?? undefined, ...entry.filter_profile },
    interests: fromWire(entry.interests),
    handle: `@${entry.username}`,
    location: entry.city ?? "",
    homeCity: entry.city ?? undefined,
    avatar: publicPhotoUrl(entry.id, entry.photo_version),
    background: backgroundOf(entry),
    distanceKm: entry.distance_km,
    publicDirectory: true,
    messageRequests: entry.message_requests,
    ...(entry.about !== undefined ? { publicAbout: entry.about ?? undefined } : {}),
    ...(entry.links !== undefined ? { publicLinks: entry.links } : {}),
    ...(entry.story !== undefined ? { publicStory: entry.story } : {}),
  };
  const existing = demo.people.find((person) => person.id === id);
  if (existing) {
    // Their own private name stays for connections; strangers see the public name.
    Object.assign(existing, existing.connected ? { ...fields, name: existing.name } : fields);
    return existing;
  }
  const person: Person = { id, cover: "", tagline: "", about: "", connected: false, following: false, mutual: 0, ...fields };
  demo.people.push(person);
  return person;
}

function register(entries: DirectoryEntry[], mode: DirectoryMode) {
  for (const entry of entries) directoryPerson(entry, mode);
}
// Signed in or not, a directory person is an `acct:` person and opens the one profile screen.
const idOf = (entry: DirectoryEntry) => ACCOUNT_PREFIX + entry.id;

/**
 * The loaded directory as people (read only; pages register them as they arrive), without
 * blocked people, connections and anyone listed already.
 */
export function directoryPeople(exclude: Set<string>): Person[] {
  const mode = directory.mode;
  const people: Person[] = [];
  for (const entry of directory.entries) {
    const id = idOf(entry);
    if (exclude.has(id) || isBlocked(id)) continue;
    const person = demo.people.find((p) => p.id === id);
    if (person && !person.connected) people.push(person);
  }
  return people;
}
