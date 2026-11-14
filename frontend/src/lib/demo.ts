import { observable } from "./store";
const browser = typeof window !== "undefined";
import * as fixtures from "./fixtures";
import { fillCircleMetadata } from "./circles";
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
} from "./types";
const KEY = "socialhub-ui-demo-v1";
const SCHEMA_VERSION = 4;
interface DemoData {
  schemaVersion: number;
  people: Person[];
  me: Person;
  posts: Post[];
  events: EventItem[];
  spaces: SpaceItem[];
  conversations: Conversation[];
  selectedEvent: string;
  selectedSpace: string;
  selectedChat: string;
  selectedPerson: string;
  meetingRequests: Record<string, string>;
  sharePresets: SharePreset[];
  projects: Project[];
  activeSharePreset: string;
  dismissedMeetingRequests: string[];
  profileTabs: Record<string, string>;
  sectionScroll: Record<string, number>;
  sectionQueries: Record<string, string>;
  contacts: {
    id: string;
    name: string;
    email: string;
    phone: string;
    notes: string;
  }[];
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
  search: "",
  section: "people" as Section,
  audience: "all",
  initialized: false,
  palette: "terracotta",
});
let toastTimer: ReturnType<typeof setTimeout>;
export function notify(message: string) {
  ui.toast = message;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => (ui.toast = ""), 3200);
}
export function saveDemo() {
  if (!browser) return;
  // Keep edited examples in the saved collection immediately, including after a
  // population reduction. Unedited generated profiles remain outside persistence.
  const changed = changedPopulationPeople(demo.people);
  if (changed.length) demo.people.push(...changed);
  try {
    localStorage.setItem(KEY, JSON.stringify(demo));
  } catch {
    notify("Your browser could not save these demo changes.");
  }
}
export function initDemo() {
  if (!browser || ui.initialized) return;
  ui.initialized = true;
  try {
    const raw = localStorage.getItem(KEY);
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
    Object.assign(demo, initial(), data);
    let changed = false;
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
      }
    }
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
    if (
      demo.schemaVersion < SCHEMA_VERSION ||
      !Number.isFinite(data.schemaVersion)
    ) {
      demo.schemaVersion = SCHEMA_VERSION;
      changed = true;
    }
    if (changed) saveDemo();
  } catch {
    notify("Saved demo data could not be loaded. Starting with the examples.");
  }
}
export function resetDemo() {
  Object.assign(demo, initial());
  resetPopulation();
  saveDemo();
  notify("Example data has been reset.");
}
export function personById(id: string) {
  return id === "me"
    ? demo.me
    : demo.people.find((p) => p.id === id) ||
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
        ? "You’re going! Added to your events."
        : "You’re no longer marked as going.",
    );
  }
}
export function toggleSpace(id: string) {
  const item = demo.spaces.find((s) => s.id === id);
  if (item) {
    item.saved = !item.saved;
    saveDemo();
    notify(item.saved ? "Space saved." : "Space removed from saved.");
  }
}
export function startChat(person: Person) {
  let chat = demo.conversations.find(
    (c) => c.personIds.length === 1 && c.personIds[0] === person.id,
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
