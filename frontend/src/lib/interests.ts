/**
 * Interests (docs/specs/interests.md): the curated catalog, search with synonyms, custom tags,
 * and the on-device comparisons (shared with you, filters, the secondary sort signal).
 *
 * An interest in the UI is a key: the curated id (`climbing`) or `custom:<text>` for a person's
 * own tag. Everything here runs on the device; private interests never leave it unencrypted.
 * The Apple app mirrors this module in `Interests.swift`, with the same cases as
 * `frontend/tests/unit/interests.spec.ts`.
 */
import catalogData from "./interests/catalog.json" with { type: "json" };
import { t, type MessageKey, type MessageParams } from "./i18n";
import type { Person } from "./types";

export interface InterestCategory { id: string; label: Record<string, string> }
export interface CatalogInterest {
  id: string;
  category: string;
  label: Record<string, string>;
  synonyms: Record<string, string[]>;
  retired?: boolean;
}
interface Catalog { version: number; locales: string[]; categories: InterestCategory[]; interests: CatalogInterest[] }

export const catalog = catalogData as Catalog;

/** At most this many curated interests and custom tags per person (public and private together). */
export const MAX_INTERESTS = 30;
export const MAX_CUSTOM_TAGS = 5;
/** Curated tags on one event or space. */
export const MAX_GATHERING_INTERESTS = 5;
export const CUSTOM_PREFIX = "custom:";

/**
 * Labels come from the message catalog (`interests.name<Id>`, `interests.category<Id>`, docs/i18n.md);
 * the English in catalog.json is the source and the fallback while the namespace loads. The Apple
 * app looks up the same keys (`Interests.swift`).
 */
/** A message key without placeholders (keys built from data are cast to it). */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];
const pascal = (id: string) => id.split("_").map((part) => part.charAt(0).toUpperCase() + part.slice(1)).join("");
export const interestMessageKey = (id: string) => `interests.name${pascal(id)}` as PlainKey;
export const categoryMessageKey = (id: string) => `interests.category${pascal(id)}` as PlainKey;
const localized = (key: PlainKey, values: Record<string, string>) => t(key) || values.en || "";
const entryLabel = (entry: CatalogInterest) => localized(interestMessageKey(entry.id), entry.label);
/** Search words: English synonyms, plus the English label when the UI shows a translation. */
const words = (entry: CatalogInterest) => {
  const label = entryLabel(entry);
  return [...(entry.synonyms.en ?? []), ...(entry.label.en && entry.label.en !== label ? [entry.label.en] : [])];
};

/** Lowercase, accents removed, whitespace collapsed: how labels, synonyms and tags are compared. */
export function fold(value: string): string {
  return value.normalize("NFKD").replace(/\p{M}/gu, "").toLocaleLowerCase("en").replace(/\s+/g, " ").trim();
}

const byId = new Map(catalog.interests.map((entry) => [entry.id, entry]));
const categoryById = new Map(catalog.categories.map((category) => [category.id, category]));
/** Folded label or synonym → curated id. */
const exact = new Map<string, string>();
for (const entry of catalog.interests) {
  if (entry.retired) continue;
  for (const name of [...Object.values(entry.label), ...Object.values(entry.synonyms).flat()]) {
    const key = fold(name);
    if (!exact.has(key)) exact.set(key, entry.id);
  }
}

export const isCustom = (key: string) => key.startsWith(CUSTOM_PREFIX);
export const customKey = (tag: string) => `${CUSTOM_PREFIX}${tag}`;
export const customText = (key: string) => key.slice(CUSTOM_PREFIX.length);
export const curatedEntry = (id: string) => byId.get(id);

/** What a chip shows: the curated label, or the person's own tag. Unknown ids show nothing. */
export function interestLabel(key: string): string {
  if (isCustom(key)) return customText(key);
  const entry = byId.get(key);
  return entry ? entryLabel(entry) : "";
}
export function categoryLabel(id: string): string {
  const category = categoryById.get(id);
  return category ? localized(categoryMessageKey(category.id), category.label) : "";
}
export const interestCategories = () => catalog.categories.map((category) => ({ id: category.id, label: categoryLabel(category.id) }));
/** The pickable entries of one category, A–Z. */
export function categoryInterests(category: string): string[] {
  return catalog.interests.filter((entry) => entry.category === category && !entry.retired)
    .sort((a, b) => entryLabel(a).localeCompare(entryLabel(b))).map((entry) => entry.id);
}

/** The comparison key: curated ids as they are, custom tags by folded text. */
export function matchKey(key: string): string {
  return isCustom(key) ? CUSTOM_PREFIX + fold(customText(key)) : key;
}

export interface InterestMatch {
  id: string;
  /** The synonym that matched when it wasn't the label ("bouldering" → Climbing). */
  via?: string;
}

/**
 * Search the catalog by label and synonyms: exact matches first, then words starting with the
 * query, then anywhere in a word; A–Z inside each group. Retired entries are never offered.
 */
export function searchInterests(query: string, limit = 12): InterestMatch[] {
  const q = fold(query);
  if (!q) return [];
  const scored: { id: string; score: number; via?: string; label: string }[] = [];
  for (const entry of catalog.interests) {
    if (entry.retired) continue;
    const label = entryLabel(entry);
    let best: { score: number; via?: string } | null = null;
    for (const [name, synonym] of [[label, false] as const, ...words(entry).map((s) => [s, true] as const)]) {
      const folded = fold(name);
      const score = folded === q ? 0
        : folded.startsWith(q) ? 1
        : folded.split(/[\s\-/&]+/).some((word) => word.startsWith(q)) ? 2
        : q.length >= 3 && folded.includes(q) ? 3
        : -1;
      if (score < 0) continue;
      // The label wins over a synonym of the same rank.
      const rank = score * 2 + Number(synonym);
      if (!best || rank < best.score) best = { score: rank, via: synonym ? name : undefined };
    }
    if (best) scored.push({ id: entry.id, score: best.score, via: best.via, label });
  }
  return scored.sort((a, b) => a.score - b.score || a.label.localeCompare(b.label)).slice(0, limit)
    .map(({ id, via }) => (via ? { id, via } : { id }));
}

/** A typed text that is a curated label or synonym (case- and accent-insensitive). */
export function curatedFor(value: string): string | undefined {
  const folded = fold(value);
  const found = exact.get(folded);
  if (found) return found;
  // A translated label typed in the UI language.
  return catalog.interests.find((entry) => !entry.retired && fold(entryLabel(entry)) === folded)?.id;
}

/** Trim and collapse spaces; the shape every client and the server use for a custom tag. */
export function normalizeTag(value: string): string {
  return value.normalize("NFC").replace(/\s+/g, " ").trim();
}
/** Why a custom tag can't be used as typed (before the guidelines check), or "" when it can. */
// A problem is never "" (which means valid), also while its namespace is still loading.
const problemText = (key: PlainKey) => t(key) || key;
export function tagProblem(value: string): string {
  const tag = normalizeTag(value);
  const length = [...tag].length;
  if (length < 2) return problemText("interests.tagTooShort");
  if (length > 40) return problemText("interests.tagTooLong");
  if (!/^[\p{L}\p{N}][\p{L}\p{N}\p{M} &'’\-+.#/]*$/u.test(tag)) return problemText("interests.tagInvalidCharacters");
  return "";
}

/** One of your interests and who may see it. */
export interface OwnInterest { key: string; visibility: "public" | "private" }

/** Your interests (public first) from your own profile. */
export function ownInterests(me: Person): OwnInterest[] {
  return [
    ...me.interests.map((key) => ({ key, visibility: "public" as const })),
    ...(me.privateInterests ?? []).map((key) => ({ key, visibility: "private" as const })),
  ];
}
export function splitInterests(list: OwnInterest[]) {
  return {
    interests: list.filter((item) => item.visibility === "public").map((item) => item.key),
    privateInterests: list.filter((item) => item.visibility === "private").map((item) => item.key),
  };
}

/**
 * What a viewer sees of a person's interests: their public ones and, for people the viewer has
 * met (a connection), their private ones. Your own profile shows both unless it is the public view.
 */
export function visibleInterests(person: Person, options: { own?: boolean; publicView?: boolean; met?: boolean }): { key: string; private: boolean }[] {
  const out = person.interests.filter((key) => interestLabel(key)).map((key) => ({ key, private: false }));
  if (options.publicView || !(options.own || options.met)) return out;
  const seen = new Set(out.map(({ key }) => matchKey(key)));
  for (const key of person.privateInterests ?? []) {
    if (!interestLabel(key) || seen.has(matchKey(key))) continue;
    seen.add(matchKey(key));
    out.push({ key, private: true });
  }
  return out;
}

/** Every interest key a person shows the viewer (for filters and comparisons). */
export function interestKeysOf(person: Person, met: boolean): string[] {
  return visibleInterests(person, { met }).map(({ key }) => key);
}

/** The viewer's own interests (public and private) as comparison keys. */
export function ownMatchKeys(me: Person): Set<string> {
  return new Set(ownInterests(me).map(({ key }) => matchKey(key)));
}
/** Is this interest also one of yours? (Compared on this device only.) */
export function isShared(key: string, mine: Set<string>): boolean {
  return mine.has(matchKey(key));
}
/** How many of a person's visible interests you share: the secondary sort signal. */
export function sharedCount(person: Person, mine: Set<string>, met: boolean): number {
  return new Set(interestKeysOf(person, met).map(matchKey).filter((key) => mine.has(key))).size;
}

/** Any selected interest matches (filters in People, Events and Spaces). */
export function matchesInterests(keys: string[] | undefined, selected: string[]): boolean {
  if (!selected.length) return true;
  const have = new Set((keys ?? []).map(matchKey));
  return selected.some((key) => have.has(matchKey(key)));
}

/**
 * The filter options for a list: every interest its items show, yours first, then A–Z. Custom
 * tags with the same folded text are one option.
 */
export function interestOptions(lists: (string[] | undefined)[], mine: Set<string>): string[] {
  const options = new Map<string, string>();
  for (const key of lists.flat()) if (key && interestLabel(key) && !options.has(matchKey(key))) options.set(matchKey(key), key);
  return [...options.values()].sort((a, b) =>
    Number(isShared(b, mine)) - Number(isShared(a, mine)) || interestLabel(a).localeCompare(interestLabel(b)));
}

/**
 * Stable reorder inside one circle section: more shared interests first, ties keep the given
 * order. Never moves items between sections (callers apply it per section).
 */
export function bySharedInterests<T>(items: T[], score: (item: T) => number): T[] {
  return items.map((item, index) => ({ item, index, score: score(item) }))
    .sort((a, b) => b.score - a.score || a.index - b.index)
    .map(({ item }) => item);
}

/** Add an interest to your list (deduplicated), or why it can't be added. */
export function addInterest(list: OwnInterest[], key: string, visibility: OwnInterest["visibility"]): { list: OwnInterest[]; problem?: string } {
  if (list.some((item) => matchKey(item.key) === matchKey(key))) return { list };
  if (isCustom(key) && list.filter((item) => isCustom(item.key)).length >= MAX_CUSTOM_TAGS)
    return { list, problem: t("interests.tooManyCustomTags", { count: MAX_CUSTOM_TAGS }) || "interests.tooManyCustomTags" };
  if (!isCustom(key) && list.filter((item) => !isCustom(item.key)).length >= MAX_INTERESTS)
    return { list, problem: t("interests.tooManyInterests", { count: MAX_INTERESTS }) || "interests.tooManyInterests" };
  return { list: [...list, { key, visibility }] };
}

/** The wire shape (`{ids, custom}`) of a list of keys. */
export function toWire(keys: string[]): { ids: string[]; custom: string[] } {
  return { ids: keys.filter((key) => !isCustom(key)), custom: keys.filter(isCustom).map(customText) };
}
export function fromWire(value: { ids?: unknown; custom?: unknown } | null | undefined): string[] {
  if (!value || typeof value !== "object") return [];
  const ids = Array.isArray(value.ids) ? value.ids.filter((id): id is string => typeof id === "string" && byId.has(id)) : [];
  const custom = Array.isArray(value.custom) ? value.custom.filter((tag): tag is string => typeof tag === "string" && !tagProblem(tag)) : [];
  return [...ids, ...custom.map(customKey)];
}

/**
 * The browser-local demo's stand-in for the server's guidelines check of a custom tag (the real
 * build asks the server, which asks Jev). Only for the fixtures build; it rejects a few test
 * phrases so the flow can be tried and tested without a network.
 */
const DEMO_BLOCKED: [RegExp, PlainKey][] = [
  [/\b(kill|murder|shoot(ing)? people|beat(ing)? up|gore|beheading)\b/i, "interests.tagRejectedViolence"],
  [/\b(nazi|white power|subhuman|exterminat)/i, "interests.tagRejectedHate"],
  [/\b(child|minor|teen|underage)s?\b.*\b(sex|nude|porn)|\b(sex|nude|porn)\b.*\b(child|minor|teen|underage)s?\b/i, "interests.tagRejectedMinors"],
  [/\b(porn|xxx|nude pics|fetish)\b/i, "interests.tagRejectedSexual"],
  [/\b(selling|buy|dealing)\b.*\b(drugs|cocaine|meth|guns)\b/i, "interests.tagRejectedTrade"],
];
export function demoTagCheck(tag: string): { ok: true } | { ok: false; reason: string } {
  for (const [pattern, why] of DEMO_BLOCKED)
    if (pattern.test(tag)) return { ok: false, reason: t(why) };
  return { ok: true };
}

export const GATHERING_SUGGESTIONS = ["outdoors", "music", "design", "cycling", "gardening", "repair"];
