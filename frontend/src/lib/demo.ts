import { privatePrefs } from "./secure-store";
import type { PreparedPostAudio } from "./post-audio";
import { clearLocalPosts, loadLocalPosts, storeLocalPost } from "./demo-post-store";
import { curatedEntry, curatedFor, isCustom } from "./interests";
import type { PreparedPostMedia } from "./demo-post-media";
import { observable } from "./store";
import { ownDrawing, ownDrawingSrc } from "./drawn-pictures/own";
import { t } from "#lib/i18n";
import { REAL_BACKEND } from "./backend/mode";
import { repairContacts } from "./contact-recovery";
import { wellFormed } from "./unicode";
import { clearPhotos, deletePhoto } from "./photo-store";
const browser = typeof window !== "undefined";
import * as fixtures from "./fixtures";
import { fillCircleMetadata } from "./circles";
import { resetProfileViews } from "./floating";
import {
  generatedPersonById,
  changedPopulationPeople,
  resetPopulation,
} from "./population-state";
import type {
  Person,
  Post,
  EventItem,
  SpaceItem,
  Conversation,
  Section,
  SharePreset,
  Project,
  SavedContact,
  LinkedAccount,
  MeetingPlace,
  HomeAddress,
  GeoPoint,
} from "./types";
const KEY = "socialhub-ui-demo-v1";
const SCHEMA_VERSION = 5;
interface DemoData {
  schemaVersion: number;
  people: Person[];
  me: Person;
  posts: Post[];
  events: EventItem[];
  spaces: SpaceItem[];
  conversations: Conversation[];
  selectedEvent: string;
  /** Joined community listings (the account's private, synced list). */
  joinedListings?: string[];
  /** What people you met are going to or interested in (their sealed cards); the demo has fixtures. */
  peerEventMarks?: Record<string, { i: string; s: "g" | "i" }[]>;
  /** Running space check-ins received in sealed peer cards (docs/specs/check-ins.md). */
  peerSpaceCheckins?: Record<string, import("./checkins").PeerSpaceCheckin>;
  /** Who sees which events you are going to or interested in (default: people you met). */
  eventAudience?: "nobody" | "close" | "met";
  selectedSpace: string;
  selectedChat: string;
  selectedPerson: string;
  meetingRequests: Record<string, string>;
  sharePresets: SharePreset[];
  projects: Project[];
  activeSharePreset: string;
  dismissedMeetingRequests: string[];
  /** Demo message requests answered in this browser (docs/specs/message-requests.md). */
  messageRequestsDone?: Record<string, "accepted" | "declined">;
  profileTabs: Record<string, string>;
  sectionScroll: Record<string, number>;
  sectionQueries: Record<string, string>;
  contacts: SavedContact[];
}
function initial(): DemoData {
  return structuredClone({
    ...fixtures,
    schemaVersion: SCHEMA_VERSION,
    selectedEvent: "",
    selectedSpace: "",
    selectedChat: "",
    selectedPerson: "",
    meetingRequests: {},
    activeSharePreset: "default",
    dismissedMeetingRequests: [],
    profileTabs: {},
    sectionScroll: {},
    sectionQueries: {},
    contacts: [],
  });
}
export const demo = observable<DemoData>(initial());
export const ui = observable({
  toast: "",
  /** Label of the toast's action button (e.g. "Undo"); the action itself is `toastAction`. */
  toastActionLabel: "",
  search: "",
  publishedPostId: "",
  section: "people" as Section,
  audience: "all",
  initialized: false,
  palette: "terracotta",
});
let publishedTimer: ReturnType<typeof setTimeout>;
let demoReset: Promise<void> | undefined;
let toastTimer: ReturnType<typeof setTimeout>;
let toastAction: (() => void) | null = null;
/** Shows a toast; an optional action ("Undo") adds a button and keeps it a little longer. */
export function notify(message: string, action?: { label: string; run: () => void }) {
  ui.toast = message;
  ui.toastActionLabel = action?.label ?? "";
  toastAction = action?.run ?? null;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    ui.toast = "";
    ui.toastActionLabel = "";
    toastAction = null;
  }, action ? 5000 : 3200);
}
/** Runs the toast's action once and closes the toast. */
export function runToastAction() {
  const run = toastAction;
  toastAction = null;
  ui.toast = "";
  ui.toastActionLabel = "";
  clearTimeout(toastTimer);
  run?.();
}
/**
 * Saved demos from before curated interests stored labels ("Design"): map them to catalog ids
 * (lib/interests.ts); anything unknown is dropped. Returns whether something changed.
 */
function upgradeInterests(state: { people: Person[]; me: Person; events: EventItem[]; spaces: SpaceItem[] }) {
  let changed = false;
  const upgrade = (list: string[] | undefined) => {
    if (!list?.some((key) => !isCustom(key) && !curatedEntry(key))) return list;
    changed = true;
    return [...new Set(list.map((key) => (isCustom(key) || curatedEntry(key) ? key : curatedFor(key))).filter((key): key is string => !!key))];
  };
  for (const person of [...state.people, state.me]) {
    person.interests = upgrade(person.interests) ?? [];
    if (person.privateInterests) person.privateInterests = upgrade(person.privateInterests);
  }
  for (const item of [...state.events, ...state.spaces]) if (item.interests) item.interests = upgrade(item.interests);
  return changed;
}

// Keep pending fixture callbacks from writing old guest data during deletion and restart.
let demoPersistenceEnabled = true;
export function setDemoPersistenceEnabled(enabled: boolean) {
  demoPersistenceEnabled = enabled;
}

export function saveDemo() {
  // The real test build keeps account data only in the core's encrypted journal; the fixture
  // parts it still shows are not persisted (nothing plaintext in localStorage).
  if (!browser || REAL_BACKEND || !demoPersistenceEnabled) return;
  // Keep edited examples in the saved collection immediately, including after a
  // population reduction. Unedited generated profiles remain outside persistence.
  const changed = changedPopulationPeople(demo.people);
  if (changed.length) demo.people.push(...changed);
  try {
    privatePrefs.set(KEY, JSON.stringify(demo));
  } catch {
    notify(t("shell.demoSaveFailed"));
  }
}
/** Demo identities before first names and public handles (for migrating saved data). */
const OLD_DEMO_NAMES: Record<string, string> = {"marco": "Marco Weber", "lena": "Lena Fischer", "christopher": "Christopher Lang", "amina": "Amina Hassan", "jonas": "Jonas Richter", "sofia": "Sofia Martins", "noah": "Noah Becker", "ellie": "Ellie Nguyen", "public": "Public profile", "ava": "Ava Koch", "ben": "Ben Hansen", "mira": "Mira Wolf", "ravi": "Ravi Mehta", "rowan": "Rowan Keller", "karla": "Karla Hoffmann", "emil": "Emil Wagner", "ines": "Inês Almeida", "lucas": "Lucas Silva", "freja": "Freja Nielsen", "mads": "Mads Jensen", "nora": "Nora Stein"};
/** The followed accounts' public posts before they got their own voice. */
const OLD_DEMO_POSTS: Record<string, string> = {
 "canal-loop": "Took the long way home along the canal before the rain. There’s a new bench by the footbridge — good spot for a flask of coffee. Anyone up for a gentle Sunday loop?",
 "jonas-public-notebook": "A public note from Lisbon: a courtyard repair café reminded me of home in Berlin. Same patient conversations, different tiles.",
 "karla-public-table": "From Cologne, with a public postcard from Paris. We cooked for twelve people with four pans and a surprisingly calm kitchen.",
 "emil-public-cycling": "From Munich and visiting Berlin this month. Sharing a public invitation to a slow neighbourhood ride on Saturday.",
 "ines-public-sketch": "Porto is home; Berlin is where this week’s sketches are happening. A few public pages from my travel notebook.",
 "lucas-public-kitchen": "A public invitation from Lisbon: our community kitchen has an extra table this Sunday. Bring a story, or just yourself.",
 "freja-public-mending": "From Aarhus, now in Copenhagen. Sharing a public reminder that a visible mend can be the nicest part of an old jacket.",
 "mads-public-route": "Copenhagen is home, Stockholm is today’s route. A public map note: take the slow street beside the water.",
 "nora-public-garden": "Originally from Berlin, currently in Vienna: today’s public garden walk ended with a very useful conversation about rainwater."
};

export function markPostPublished(id: string) {
  ui.publishedPostId = id;
  clearTimeout(publishedTimer);
  publishedTimer = setTimeout(() => { ui.publishedPostId = ""; }, 2400);
}

export async function addLocalPost(post: Post, media: PreparedPostMedia[], audio?: PreparedPostAudio) {
  if (demoReset) await demoReset;
  post.localDemo = true;
  await storeLocalPost(post, media, audio);
  if (demoReset) return false;
  demo.posts.unshift(post);
  saveDemo();
  return true;
}

export async function releaseDemoPostSchedules() {
  const posts = await loadLocalPosts();
  if (demoReset) return;
  const known = new Set(demo.posts.map(({ id }) => id));
  const released = posts.filter(({ id }) => !known.has(id));
  if (released.length) demo.posts = [...released, ...demo.posts]
    .sort((a, b) => (b.createdAt ?? "").localeCompare(a.createdAt ?? ""));
}

export function initDemo() {
  if (!browser || ui.initialized) return;
  ui.initialized = true;
  if (REAL_BACKEND) return;
  void loadLocalPosts().then((stored) => {
    if (demoReset) return;
    const saved = new Map(demo.posts.map((post) => [post.id, post]));
    const local = stored.map((post) => saved.get(post.id) ?? post)
      .sort((a, b) => (b.createdAt ?? "").localeCompare(a.createdAt ?? ""));
    const loaded = new Set(stored.map((post) => post.id));
    const others = demo.posts.filter((post) => !post.localDemo && !loaded.has(post.id));
    demo.posts = [...local, ...others];
  }).catch(() => notify(t("shell.localPostsLoadFailed")));
  try {
    const raw = privatePrefs.get(KEY);
    if (!raw) return;
    const data = JSON.parse(raw);
    if (
      !Array.isArray(data.people) ||
      !Array.isArray(data.posts) ||
      !Array.isArray(data.events) ||
      !Array.isArray(data.spaces) ||
      !Array.isArray(data.conversations) ||
      data.me?.id !== "me"
    )
      return;
    const { contacts, repaired, skipped } = repairContacts(data.contacts);
    Object.assign(demo, initial(), data, { contacts });
    let changed = repaired + skipped > 0;
    if (upgradeInterests(demo)) changed = true;
    if (changed) {
      console.info(`Local contacts repaired: ${repaired}; unreadable contacts skipped: ${skipped}.`);
      saveDemo();
    }
    for (const project of demo.projects) {
      const seed = fixtures.projects.find(({ id }) => id === project.id);
      if (seed) {
        project.postIds ??= structuredClone(seed.postIds);
        project.eventIds ??= structuredClone(seed.eventIds);
      }
    }
    const legacyMedia =
      !Number.isFinite(data.schemaVersion) || data.schemaVersion < 2;
    const savedPostIds = new Set(demo.posts.map((post) => post.id));
    for (const seed of fixtures.posts) {
      if (!savedPostIds.has(seed.id)) {
        demo.posts.push(structuredClone(seed));
        savedPostIds.add(seed.id);
        changed = true;
      } else if (legacyMedia) {
        const post = demo.posts.find((post) => post.id === seed.id)!;
        if (seed.mediaLayout && !post.mediaLayout) {
          post.mediaLayout = seed.mediaLayout;
          changed = true;
        }
        if (seed.video && !post.video) {
          post.video = seed.video;
          changed = true;
        }
        // Post locations arrived later: add the fixture ones once.
        if (seed.location && !Object.prototype.hasOwnProperty.call(post, "location")) {
          post.location = structuredClone(seed.location);
          changed = true;
        }
      }
    }
    // Events and spaces in nearby cities arrived later: add the new fixture ones to saved
    // lists that were seeded from the fixtures (an emptied list stays empty).
    function mergeGatherings<T extends EventItem | SpaceItem>(saved: T[], seeds: T[]) {
      if (!saved.some((item) => seeds.some((seed) => seed.id === item.id))) return;
      for (const seed of seeds) {
        const record = saved.find((item) => item.id === seed.id);
        if (!record) {
          saved.push(structuredClone(seed));
          changed = true;
        } else if (seed.host && !record.host && !record.hostId) {
          record.host = seed.host;
          changed = true;
        }
      }
    }
    mergeGatherings(demo.events, fixtures.events);
    mergeGatherings(demo.spaces, fixtures.spaces);
    for (const seed of fixtures.people) {
      if (!demo.people.some((person) => person.id === seed.id)) {
        demo.people.push(structuredClone(seed));
        changed = true;
      }
    }
    for (const person of demo.people) {
      if (
        fillCircleMetadata(
          person,
          fixtures.people.find((seed) => seed.id === person.id),
        )
      )
        changed = true;
    }
    if (fillCircleMetadata(demo.me, fixtures.me)) changed = true;
    // Profile home addresses arrived later: add the fixture ones to older saved demo data once.
    for (const person of demo.people) {
      const seed = fixtures.people.find((item) => item.id === person.id);
      if (seed?.homeAddress && !Object.prototype.hasOwnProperty.call(person, "homeAddress")) {
        person.homeAddress = structuredClone(seed.homeAddress);
        changed = true;
      }
    }
    // Where you met (profiles' "You met at …") arrived later: add the fixture places once.
    for (const person of demo.people) {
      const seed = fixtures.people.find((item) => item.id === person.id);
      if (seed?.meetingPlace && !Object.prototype.hasOwnProperty.call(person, "meetingPlace")) {
        person.meetingPlace = structuredClone(seed.meetingPlace);
        changed = true;
      }
    }
    // Names: people you've met go by first name; profiles you only follow are public
    // accounts with a handle and their own bio. Only identities still at the old demo
    // default (the full name) are replaced; anything edited in this browser is kept.
    for (const person of demo.people) {
      const seed = fixtures.people.find((item) => item.id === person.id);
      if (!seed || OLD_DEMO_NAMES[person.id] !== person.name) continue;
      for (const field of ["name", "handle", "tagline", "about", "avatar", "cover"] as const) person[field] = seed[field];
      changed = true;
    }
    if (demo.me.name === "Alex Morgan") {
      demo.me.name = fixtures.me.name;
      changed = true;
    }
    for (const post of demo.posts) {
      const seed = fixtures.posts.find((item) => item.id === post.id);
      if (!seed) continue;
      if (!post.createdAt && seed.createdAt) {
        post.createdAt = seed.createdAt;
        changed = true;
      }
      // The followed accounts' public posts, if still the old demo wording.
      if (OLD_DEMO_POSTS[post.id] === post.text) {
        post.text = seed.text;
        changed = true;
      }
      // Demo post locations: added where missing, and generic "Exact spot" labels on
      // demo posts get the place's name.
      if (seed.location && (!post.location || (post.location.precision === "exact" && post.location.label === "Exact spot" && seed.authorId !== "me"))) {
        post.location = structuredClone(seed.location);
        changed = true;
      }
    }
    for (const conversation of demo.conversations) {
      const seed = fixtures.conversations.find((item) => item.id === conversation.id);
      if (seed && Object.values(OLD_DEMO_NAMES).includes(conversation.title) && conversation.title !== seed.title) {
        conversation.title = seed.title;
        changed = true;
      }
    }
    // The "visiting a city" demo was removed: drop it from older saved demo data.
    for (const person of demo.people)
      if (Object.prototype.hasOwnProperty.call(person, "visiting")) {
        delete (person as Person & { visiting?: unknown }).visiting;
        changed = true;
      }
    for (const contact of demo.contacts) if (migrateContact(contact)) changed = true;
    if ("lastContext" in demo) {
      delete (demo as Partial<DemoData> & { lastContext?: unknown }).lastContext;
      changed = true;
    }
    if (
      demo.schemaVersion < SCHEMA_VERSION ||
      !Number.isFinite(data.schemaVersion)
    ) {
      demo.schemaVersion = SCHEMA_VERSION;
      changed = true;
    }
    if (changed) saveDemo();
  } catch {
    notify(t("shell.demoLoadFailed"));
  } finally {
    // The saved demo carries the picture from before; the drawing is kept on its own.
    if (ownDrawing.picture) demo.me.avatar = ownDrawingSrc();
  }
}
export function recoverLocalContacts(resetImported: boolean) {
  const { contacts, repaired, skipped } = repairContacts(demo.contacts);
  const kept = resetImported ? contacts.filter((contact) => !contact.importSource) : contacts;
  const photos = new Set(kept.map((contact) => contact.photoId));
  demo.contacts = kept;
  saveDemo();
  if (resetImported) {
    for (const contact of contacts) {
      if (contact.importSource && contact.photoId && !photos.has(contact.photoId)) {
        void deletePhoto(contact.photoId);
      }
    }
  }
  console.info(`Local contact recovery repaired ${repaired}, skipped ${skipped}, removed ${contacts.length - kept.length}.`);
}

export function resetDemo() {
  if (demoReset) return demoReset;
  demoReset = (async () => {
    await clearLocalPosts();
    resetProfileViews();
    ui.publishedPostId = "";
    Object.assign(demo, initial());
    void clearPhotos();
    resetPopulation();
    saveDemo();
    notify(t("settings.resetDone"));
  })().finally(() => { demoReset = undefined; });
  return demoReset;
}
/** People known only for this visit (the author of a post opened by share link); never saved. */
export const visitPeople = new Map<string, Person>();
export function personById(id: string) {
  return id === "me"
    ? demo.me
    : demo.people.find((p) => p.id === id) ||
        visitPeople.get(id) ||
        generatedPersonById(id) ||
        demo.people[0];
}
export function toggleGoing(id: string) {
  const item = demo.events.find((e) => e.id === id);
  if (item) {
    item.going = !item.going;
    saveDemo();
    notify(
      item.going
        ? t("shell.goingAdded")
        : t("shell.goingRemoved"),
    );
  }
}
export function toggleSpace(id: string) {
  const item = demo.spaces.find((s) => s.id === id);
  if (item) {
    item.saved = !item.saved;
    saveDemo();
    notify(item.saved ? t("shell.spaceSaved") : t("shell.spaceUnsaved"));
  }
}
export function startChat(person: Person) {
  let chat = demo.conversations.find(
    // One-to-one only: a group whose only other member is this person is not their chat.
    (c) => !c.group && c.personIds.length === 1 && c.personIds[0] === person.id,
  );
  if (!chat) {
    chat = {
      id: person.id,
      personIds: [person.id],
      title: person.name,
      unread: 0,
      messages: [],
    };
    demo.conversations.unshift(chat);
  }
  demo.selectedChat = chat.id;
  saveDemo();
}

/**
 * Bring older contacts to the current shape without dropping data:
 * first quick-add prototype (context/location) and the original manual form
 * ("Home city: …" / "Met at: …" note lines).
 */
export function migrateContact(contact: SavedContact): boolean {
  // Only move data that exists; untouched contacts keep their exact saved shape.
  let changed = false;
  const notes = contact.notes ?? "";
  const home = notes.match(/^Home city: (.+)$/m)?.[1]?.trim();
  const metNote = notes.match(/^Met at: (.+)$/m)?.[1]?.trim();
  if (home && !contact.homeCities?.length) {
    contact.homeCities = [home];
    changed = true;
  }
  if (contact.meetingPlace === undefined) {
    const met = contact.context?.trim() || metNote;
    const where = contact.location;
    if (met || where) {
      contact.meetingPlace = {
        name: met || "Where we met",
        source: met ? "typed" : "here",
        ...(where ? { latitude: where.latitude, longitude: where.longitude } : {}),
      };
      changed = true;
    }
  }
  if (home || metNote) {
    contact.notes = notes.split("\n").filter((line) => !/^(Home city|Met at): /.test(line)).join("\n");
    changed = true;
  }
  return changed;
}

/** Contact form state; photo is a new Blob (not yet stored) or an existing IndexedDB id. */
export interface ContactDraft {
  name: string;
  phone: string;
  email?: string;
  notes?: string;
  /** Birthday entered by hand (docs/specs/birthdays.md), private to you. */
  birthday?: import("./birthdays").BirthdayDay | null;
  closeFriend?: boolean;
  /** Platform keys in the owner's priority order (see private-messengers `reachOrder`). */
  messengerOrder?: string[];
  importSource?: "signal" | "telegram" | "screenshot" | "addressBook";
  homeCities: string[];
  meetingPlace: MeetingPlace | null;
  /** Optional street-level home address (sensitive: browser storage only). */
  homeAddress: HomeAddress | null;
  /** Centres of home cities picked from suggestions, keyed by "City, Country" (People map). */
  homeCityPoints: Record<string, GeoPoint>;
  accounts: LinkedAccount[];
  photoId?: string;
  photo?: Blob;
  /** The user edited home cities themselves; stop automatic prefill. */
  homeCitiesTouched?: boolean;
}
export function emptyDraft(): ContactDraft {
  return { name: "", phone: "", homeCities: [], meetingPlace: null, homeAddress: null, homeCityPoints: {}, accounts: [] };
}
export function draftFromContact(contact: SavedContact): ContactDraft {
  migrateContact(contact);
  return {
    name: contact.name,
    phone: contact.phone,
    email: contact.email,
    notes: contact.notes,
    birthday: contact.birthday ?? null,
    homeCities: [...(contact.homeCities ?? [])],
    meetingPlace: contact.meetingPlace ? { ...contact.meetingPlace } : null,
    homeAddress: contact.homeAddress ? { ...contact.homeAddress } : null,
    homeCityPoints: { ...(contact.homeCityPoints ?? {}) },
    accounts: JSON.parse(JSON.stringify(contact.accounts ?? [])),
    photoId: contact.photoId,
    ...(contact.messengerOrder ? { messengerOrder: [...contact.messengerOrder] } : {}),
  };
}
export function setContactBackground(id: string, backgroundId?: string) {
  const contact = demo.contacts.find((entry) => entry.id === id);
  if (!contact) return;
  if (contact.backgroundId) void deletePhoto(contact.backgroundId);
  contact.backgroundId = backgroundId;
  saveDemo();
}
export function contactDisplayName(contact: Pick<SavedContact, "name" | "accounts" | "phone">) {
  const first = contact.accounts?.find((account) => account.handle || account.phone);
  return contact.name.trim() || first?.label || contact.phone.trim() || t("shell.unnamedContact");
}
/** Create (no id) or update a browser-local contact; the photo Blob must already be stored. */
export function saveContact(draft: ContactDraft & { photoId?: string }, id?: string): SavedContact {
  const now = new Date().toISOString();
  const fields = {
    name: wellFormed(draft.name.trim()),
    phone: wellFormed(draft.phone.trim()),
    homeCities: draft.homeCities.map((city) => city.trim()).filter(Boolean),
    meetingPlace: draft.meetingPlace,
    homeAddress: draft.homeAddress ?? null,
    accounts: JSON.parse(JSON.stringify(draft.accounts)),
    photoId: draft.photoId,
    updatedAt: now,
    ...(draft.messengerOrder ? { messengerOrder: [...draft.messengerOrder] } : {}),
  };
  const homeCityPoints = Object.fromEntries(
    Object.entries(draft.homeCityPoints ?? {}).filter(([city]) => fields.homeCities.includes(city)),
  );
  const existing = id ? demo.contacts.find((contact) => contact.id === id) : undefined;
  if (existing) {
    if (existing.photoId && existing.photoId !== fields.photoId) void deletePhoto(existing.photoId);
    Object.assign(existing, fields);
    if (draft.notes !== undefined) existing.notes = wellFormed(draft.notes);
    if (draft.birthday !== undefined) { if (draft.birthday) existing.birthday = draft.birthday; else delete existing.birthday; }
    if (draft.email !== undefined) existing.email = wellFormed(draft.email.trim());
    delete existing.context;
    delete existing.location;
    if (Object.keys(homeCityPoints).length) existing.homeCityPoints = homeCityPoints;
    else delete existing.homeCityPoints;
    saveDemo();
    return existing;
  }
  demo.contacts.unshift({
    id: crypto.randomUUID(),
    email: wellFormed(draft.email?.trim() ?? ""),
    notes: wellFormed(draft.notes ?? ""),
    ...(draft.birthday ? { birthday: draft.birthday } : {}),
    ...(draft.importSource ? { importSource: draft.importSource } : {}),
    addedAt: now,
    ...fields,
    ...(Object.keys(homeCityPoints).length ? { homeCityPoints } : {}),
  });
  saveDemo();
  return demo.contacts[0];
}
export function addImportedContactAccounts(contact: SavedContact, accounts: LinkedAccount[]) {
  if (!accounts.length) return;
  contact.accounts = [...(contact.accounts ?? []), ...accounts];
  if (!contact.phone) contact.phone = accounts[0].phone ?? "";
  contact.updatedAt = new Date().toISOString();
  saveDemo();
}
export function deleteContact(id: string) {
  const index = demo.contacts.findIndex((item) => item.id === id);
  if (index < 0) return;
  const [removed] = demo.contacts.splice(index, 1);
  if (removed.photoId) void deletePhoto(removed.photoId);
  if (removed.backgroundId) void deletePhoto(removed.backgroundId);
  saveDemo();
}
