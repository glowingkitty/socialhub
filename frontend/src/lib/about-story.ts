/**
 * The About me story (owner request, 5 Dec 2026; docs/specs/private-profile.md "About me story"):
 * a few prompt cards, a linked project and highlighted photos in one free order.
 *
 * Storage: every item is either for "People you've met" (default; the end-to-end encrypted private
 * profile's `story`, sealed by the core) or for "Everyone" (the public profile's `story`, each
 * answer checked against the community guidelines by the server). The public list is stored in
 * order; a private item stores `after`, the id of the public item it follows (none: at the start),
 * so the public list never shows gaps. The owner and connections see both merged; everyone else the
 * public list. Projects and photos are stored as ids only and each viewer resolves them through the
 * normal access path, so only what that viewer may see appears. Native: SocialHubKit/AboutStory.swift.
 */
import catalog from "./story-prompts.json" with { type: "json" };
import { t, type MessageKey, type MessageParams } from "./i18n";

/** A message key without placeholders (keys built from data are cast to it). */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];


export type StoryVisibility = "met" | "public";
export type StoryContent =
  | { kind: "prompt"; prompt: string; answer: string }
  | { kind: "project"; project: string }
  | { kind: "photos"; posts: string[] };
/** One item as stored (public list, or private list with its anchor). */
export type WireStoryItem = StoryContent & { id: string; after?: string | null };
/** One item in the owner's single order. */
export type StoryItem = StoryContent & { id: string; visibility: StoryVisibility };

/** Items in the whole story; characters per answer; posts per photo item (server and core agree). */
export const STORY_MAX_ITEMS = 12;
export const STORY_ANSWER_MAX = 250;
export const STORY_PHOTOS_MAX = 6;

interface Prompt { id: string; text: string; retired?: boolean }
const ALL = (catalog as { prompts: Prompt[] }).prompts;
/** The prompts offered when adding a card (retired ones still show on old cards). */
export const STORY_PROMPTS: Prompt[] = ALL.filter((prompt) => !prompt.retired);
/** The message key of a prompt (`story.prompt<Id>`; the Apple kit uses the same keys). */
export const promptMessageKey = (id: string) =>
  `story.prompt${id.split("_").map((part) => part.charAt(0).toUpperCase() + part.slice(1)).join("")}` as PlainKey;
/** A prompt in the UI language; the English in story-prompts.json is the source and the fallback. */
export function promptText(id: string): string {
  const english = ALL.find((prompt) => prompt.id === id)?.text ?? "";
  return english && (t(promptMessageKey(id)) || english);
}

/** A new item id: 12 characters of `[a-z0-9]`. */
export function newStoryId(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(12));
  return Array.from(bytes, (byte) => "abcdefghijklmnopqrstuvwxyz0123456789"[byte % 36]).join("");
}

function content(item: StoryContent): StoryContent {
  if (item.kind === "prompt") return { kind: "prompt", prompt: item.prompt, answer: item.answer };
  if (item.kind === "project") return { kind: "project", project: item.project };
  return { kind: "photos", posts: [...item.posts] };
}
function valid(item: unknown): item is WireStoryItem {
  const value = item as WireStoryItem | null;
  if (!value || typeof value.id !== "string") return false;
  if (value.kind === "prompt") return typeof value.prompt === "string" && typeof value.answer === "string" && !!promptText(value.prompt);
  if (value.kind === "project") return typeof value.project === "string";
  return value.kind === "photos" && Array.isArray(value.posts) && value.posts.every((id) => typeof id === "string");
}

/** The owner's order → the public list (in order) and the private list (anchored). */
export function splitStory(items: StoryItem[]): { public: WireStoryItem[]; private: WireStoryItem[] } {
  const pub: WireStoryItem[] = [];
  const priv: WireStoryItem[] = [];
  let anchor: string | null = null;
  for (const item of items) {
    if (item.visibility === "public") {
      pub.push({ id: item.id, ...content(item) });
      anchor = item.id;
    } else {
      priv.push({ id: item.id, ...content(item), ...(anchor ? { after: anchor } : {}) });
    }
  }
  return { public: pub, private: priv };
}

/**
 * The single order from both lists: private items without an anchor first, then each public item
 * followed by the private items anchored to it; a private item whose public anchor is gone (or
 * that this viewer can't see) goes to the end.
 */
export function mergeStory(publicItems: unknown = [], privateItems: unknown = []): StoryItem[] {
  const pub = (Array.isArray(publicItems) ? publicItems : []).filter(valid);
  const priv = (Array.isArray(privateItems) ? privateItems : []).filter(valid);
  const ids = new Set(pub.map(({ id }) => id));
  const seen = new Set<string>();
  const out: StoryItem[] = [];
  const add = (item: WireStoryItem, visibility: StoryVisibility) => {
    if (seen.has(item.id)) return;
    seen.add(item.id);
    out.push({ id: item.id, visibility, ...content(item) });
  };
  priv.filter((item) => !item.after).forEach((item) => add(item, "met"));
  for (const item of pub) {
    add(item, "public");
    priv.filter((p) => p.after === item.id).forEach((p) => add(p, "met"));
  }
  priv.filter((item) => item.after && !ids.has(item.after)).forEach((item) => add(item, "met"));
  return out.slice(0, STORY_MAX_ITEMS);
}

/** Move one item from `from` to `to` (both indexes in the current list). */
export function moveStoryItem<T>(items: T[], from: number, to: number): T[] {
  if (from === to || from < 0 || to < 0 || from >= items.length || to >= items.length) return items;
  const next = [...items];
  const [moved] = next.splice(from, 1);
  next.splice(to, 0, moved);
  return next;
}

/** Same lists (to skip a save that changes nothing). */
export function sameStory(a: WireStoryItem[], b: WireStoryItem[]): boolean {
  return JSON.stringify(a) === JSON.stringify(b);
}
