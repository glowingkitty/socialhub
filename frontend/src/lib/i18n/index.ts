/**
 * UI language (docs/i18n.md). Messages are ICU MessageFormat in `messages/<lang>/<namespace>.json`,
 * shared with the Apple app (`L10n.<Namespace>.<key>`) and the server (`server`, `email` namespaces).
 *
 *   t("chats.emptyTitle")                       plain text
 *   t("posts.count", { count: 3 })              placeholders and plurals
 *   <T k="legal.agree" values={{ link: (c) => <a href="#terms">{c}</a> }} />   rich text
 *
 * Loading (scales to many languages): nothing is bundled. Every `<lang>/<namespace>.json` is its own
 * content-hashed JSON file; only the active language's files are fetched. The core namespaces
 * and the current section's namespaces load before the first render (no flash of another
 * language); the rest load with their section or when the browser is idle. English is fetched
 * only for a language marked partial (missing keys). Fetched files are kept in the Cache API for
 * offline starts.
 *
 * The language follows the browser (navigator.languages) unless the person picked one in
 * Settings → Appearance → Language; English is the default and the fallback. `?lang=xx` overrides
 * both for one page load (tests, proof); `?lang=en-XA` (long, accented) and `?lang=ar-XB`
 * (right-to-left) are pseudo-locales for layout checks.
 *
 * Only UI text is translated. Posts, chats, names and other content people write never are.
 */
import { IntlMessageFormat } from "intl-messageformat";
import { createElement, Fragment, useSyncExternalStore, type ReactNode } from "react";
import manifest from "./manifest.generated";
import { sectionForUrl } from "../navigation";
import { CORE_NAMESPACES, SECTION_NAMESPACES } from "./namespaces";
import { pseudoText, PSEUDO_LOCALES } from "./pseudo";
import type { MessageKey, MessageParams } from "./keys.generated";

export type { MessageKey, MessageParams, PlainMessageKey } from "./keys.generated";
export type Language = string;
export interface LanguageInfo { code: Language; name: string; dir: "ltr" | "rtl"; partial: boolean }
export const LANGUAGES: readonly LanguageInfo[] = manifest.languages as LanguageInfo[];
export const DEFAULT_LANGUAGE = "en";
const SUPPORTED = new Set(LANGUAGES.map((l) => l.code));
const STORAGE_KEY = "socialhub-language";
const CACHE = "socialhub-i18n-v1";

/** `<lang>/<ns>` → hashed URL of the JSON file (only URLs are bundled, never messages). The server's
 * (`server`, `email`) and Apple-only namespaces (`watch`, `nativeSpeech`) are never fetched by the web app. */
const URLS: Record<string, string> = {};
let globbed: Record<string, string> = {};
try {
  globbed = import.meta.glob<string>(["./messages/*/*.json", "!./messages/*/server.json", "!./messages/*/email.json", "!./messages/*/watch.json", "!./messages/*/nativeSpeech.json"], { eager: true, query: "?url&no-inline", import: "default" });
} catch {
  // Outside Vite (Node unit specs): playwright.config.ts preloads English instead (below).
}
for (const [path, url] of Object.entries(globbed)) {
  const [, lang, file] = path.match(/messages\/([^/]+)\/([^/]+)\.json$/)!;
  URLS[`${lang}/${file}`] = url;
}
const MISSING = manifest.missing as Record<Language, string[]>;

type Messages = Record<string, string>;
/** loaded[lang][ns] */
const loaded: Record<Language, Record<string, Messages>> = {};
const pending = new Map<string, Promise<void>>();
/** Node unit specs: English messages preloaded by playwright.config.ts (`<ns>` → messages). */
const preloaded = (globalThis as { __SOCIALHUB_I18N_EN__?: Record<string, Messages> }).__SOCIALHUB_I18N_EN__;
if (preloaded) loaded[DEFAULT_LANGUAGE] = { ...preloaded };
const formats = new Map<string, IntlMessageFormat>();
let current: Language = DEFAULT_LANGUAGE;
let pseudo: string | null = null;
let preference: Language | null = null;
let revision = 0;
let switchRevision = 0;
const listeners = new Set<() => void>();

function notify() {
  revision++;
  formats.clear();
  for (const listener of listeners) listener();
}

/** The person's choice: a language code, or null for the browser's language. */
function storedPreference(): Language | null {
  try {
    const value = localStorage.getItem(STORAGE_KEY);
    return value && SUPPORTED.has(value) ? value : null;
  } catch {
    return null;
  }
}

/** The first supported language in the browser's list (`de-AT` → `de`), else English. */
export function browserLanguage(list: readonly string[] = typeof navigator === "undefined" ? [] : navigator.languages ?? [navigator.language]): Language {
  for (const tag of list) {
    const parts = tag.toLowerCase().replaceAll("_", "-").split("-");
    while (parts.length) {
      const match = LANGUAGES.find(({ code }) => code.toLowerCase() === parts.join("-"));
      if (match) return match.code;
      parts.pop();
    }
  }
  return DEFAULT_LANGUAGE;
}

function queryLanguage(): string | null {
  if (typeof location === "undefined") return null;
  const value = new URLSearchParams(location.search).get("lang");
  return value && (SUPPORTED.has(value) || PSEUDO_LOCALES.includes(value)) ? value : null;
}

async function fetchJson(url: string): Promise<Messages> {
  const immutable = !import.meta.env?.DEV && !url.startsWith("data:");
  let cache: Cache | null = null;
  try {
    cache = immutable && typeof caches !== "undefined" ? await caches.open(CACHE) : null;
    const hit = await cache?.match(url);
    if (hit) return (await hit.json()) as Messages;
  } catch {
    cache = null;
  }
  const response = await fetch(url);
  if (!response.ok) throw new Error(`i18n: ${url} ${response.status}`);
  if (cache) void cache.put(url, response.clone()).catch(() => {});
  return (await response.json()) as Messages;
}

/** Fetch one namespace of one language once (and English too when that language lacks keys there). */
function loadNamespace(lang: Language, ns: string): Promise<void> {
  const id = `${lang}/${ns}`;
  if (loaded[lang]?.[ns]) return Promise.resolve();
  let promise = pending.get(id);
  if (!promise) {
    const needsEnglish = lang !== DEFAULT_LANGUAGE && MISSING[lang]?.includes(ns);
    promise = Promise.all([
      URLS[id] ? fetchJson(URLS[id]) : Promise.resolve({}),
      needsEnglish ? loadNamespace(DEFAULT_LANGUAGE, ns) : Promise.resolve(),
    ]).then(([messages]) => {
      (loaded[lang] ??= {})[ns] = messages;
      pending.delete(id);
    }, (error) => {
      pending.delete(id);
      throw error;
    });
    pending.set(id, promise);
  }
  return promise;
}

/** Load namespaces of the active language (e.g. before showing a section). Resolves when ready. */
export async function loadNamespaces(namespaces: readonly string[]) {
  const lang = pseudo ? DEFAULT_LANGUAGE : current;
  const missing = namespaces.filter((ns) => !loaded[lang]?.[ns]);
  if (!missing.length) return;
  await Promise.all(missing.map((ns) => loadNamespace(lang, ns).catch(() => loadNamespace(DEFAULT_LANGUAGE, ns))));
  notify();
}

/** Namespaces of a section (`#chats/…` → chats, calls, …) for preloading on navigation. */
export function sectionNamespaces(section: string | null | undefined): readonly string[] {
  return (section && SECTION_NAMESPACES[section]) || [];
}
function sectionFromUrl(): string | null {
  if (typeof location === "undefined") return null;
  return sectionForUrl(new URL(location.href));
}

function allNamespaces(lang: Language) {
  return Object.keys(URLS).filter((id) => id.startsWith(`${lang}/`)).map((id) => id.slice(lang.length + 1));
}

/** After the first render: fetch the active language's other namespaces when the browser is idle. */
function prefetchRest() {
  if (typeof window === "undefined") return;
  const run = () => void loadNamespaces(allNamespaces(pseudo ? DEFAULT_LANGUAGE : current)).catch(() => {});
  if ("requestIdleCallback" in window) window.requestIdleCallback(run, { timeout: 4000 });
  else setTimeout(run, 1500);
}

function applyDocument() {
  if (typeof document === "undefined") return;
  const info = LANGUAGES.find((l) => l.code === current);
  document.documentElement.lang = pseudo ?? current;
  document.documentElement.dir = pseudo === "ar-XB" ? "rtl" : info?.dir ?? "ltr";
}

/**
 * Before the first render: choose the language and load the core namespaces plus the current
 * section's, so the first paint is already in the right language. Never throws; English stays
 * on failure. Runs once (main.tsx starts it while private values unseal; product-entry awaits it).
 */
let started: Promise<void> | null = null;
export function initI18n(): Promise<void> {
  return started ??= startI18n();
}
async function startI18n() {
  preference = storedPreference();
  const requested = queryLanguage();
  pseudo = requested && PSEUDO_LOCALES.includes(requested) ? requested : null;
  current = pseudo ? DEFAULT_LANGUAGE : requested ?? preference ?? browserLanguage();
  const first = [...CORE_NAMESPACES, ...sectionNamespaces(sectionFromUrl())];
  if (typeof location !== "undefined" && new URLSearchParams(location.search).get("signed-out") === "elsewhere") {
    first.push("privacy");
  }
  try {
    await Promise.all(first.map((ns) => loadNamespace(current, ns)));
  } catch {
    current = DEFAULT_LANGUAGE;
    await loadNamespaces(first).catch(() => {});
  }
  applyDocument();
  notify();
  prefetchRest();
  if (typeof window !== "undefined") {
    window.addEventListener("languagechange", () => {
      if (preference === null && !queryLanguage()) void switchTo(browserLanguage());
    });
  }
}

async function switchTo(lang: Language) {
  const request = ++switchRevision;
  if (lang === current && !pseudo) {
    notify();
    return;
  }
  const wanted = new Set([
    ...CORE_NAMESPACES,
    ...sectionNamespaces(sectionFromUrl()),
    ...Object.keys(loaded[current] ?? {}),
  ]);
  let target = lang;
  try {
    await Promise.all([...wanted].map((ns) => loadNamespace(target, ns)));
  } catch {
    target = DEFAULT_LANGUAGE;
    await Promise.all([...wanted].map((ns) => loadNamespace(target, ns).catch(() => {})));
  }
  if (request !== switchRevision) return;
  pseudo = null;
  current = target;
  applyDocument();
  notify();
  if (target === lang) {
    for (const listener of preferenceListeners) listener(current);
  }
  prefetchRest();
}

/** The language in use (`en`, `de`, …). */
export function language(): Language {
  return current;
}
/** The saved choice: a code, or null for "System default". */
export function languagePreference(): Language | null {
  return preference;
}
/** Settings → Language. `null` follows the browser again. Resolves once the new language shows. */
export async function setLanguagePreference(next: Language | null) {
  preference = next && SUPPORTED.has(next) ? next : null;
  try {
    if (preference) localStorage.setItem(STORAGE_KEY, preference);
    else localStorage.removeItem(STORAGE_KEY);
  } catch {
    // Private mode: the choice lasts for this page.
  }
  await switchTo(preference ?? browserLanguage());
}
const preferenceListeners = new Set<(lang: Language) => void>();
/** Called when the active language changes, including when it follows the browser. */
export function onLanguageChosen(listener: (lang: Language) => void) {
  preferenceListeners.add(listener);
  return () => preferenceListeners.delete(listener);
}

export function subscribeLanguage(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}
/** Re-renders when the language changes or a namespace arrives; returns the language code. */
export function useLanguage(): Language {
  useSyncExternalStore(subscribeLanguage, () => revision, () => revision);
  return current;
}

function message(key: string): { text: string; lang: Language } | null {
  const dot = key.indexOf(".");
  const ns = key.slice(0, dot);
  const name = key.slice(dot + 1);
  const lang = pseudo ? DEFAULT_LANGUAGE : current;
  const own = loaded[lang]?.[ns];
  if (own && own[name] !== undefined) return { text: own[name], lang };
  const english = loaded[DEFAULT_LANGUAGE]?.[ns]?.[name];
  if (english !== undefined) return { text: english, lang: DEFAULT_LANGUAGE };
  if (!own) {
    // Not loaded yet (a component outside its section): fetch it; the app re-renders when it arrives.
    void loadNamespaces([ns]).catch(() => {});
  } else if (import.meta.env?.DEV) console.warn(`i18n: missing message ${key}`);
  return null;
}

function formatter(key: string) {
  const cacheKey = `${current}\u0000${pseudo}\u0000${key}`;
  let format = formats.get(cacheKey);
  if (!format) {
    const found = message(key);
    if (!found) return null;
    format = new IntlMessageFormat(found.text, pseudo ? "en" : found.lang, undefined, { ignoreTag: false });
    formats.set(cacheKey, format);
  }
  return format;
}

type Args<K extends MessageKey> = MessageParams[K] extends undefined ? [] : [MessageParams[K]];

/**
 * The message for `key` in the current language, as plain text. Empty while its namespace is
 * still loading (never another language's text).
 */
export function t<K extends MessageKey>(key: K, ...args: Args<K>): string {
  const format = formatter(key);
  if (!format) return "";
  const result = format.format(args[0] as never);
  const text = Array.isArray(result) ? result.join("") : String(result);
  return pseudo ? pseudoText(text, pseudo) : text;
}

/** A message with rich-text tags (`<link>…</link>`) rendered through functions in `values`. */
export function tRich<K extends MessageKey>(key: K, values: NonNullable<MessageParams[K]>): ReactNode {
  const format = formatter(key);
  if (!format) return null;
  const result = format.format<ReactNode>(values as never);
  if (!Array.isArray(result)) return result;
  return createElement(Fragment, null, ...result.map((part, i) => (typeof part === "string" ? (pseudo ? pseudoText(part, pseudo) : part) : typeof part === "number" ? part : createElement(Fragment, { key: i }, part))));
}

/** `<T k="…" values={…} />`: `tRich` as a component (re-renders on language change). */
export function T<K extends MessageKey>({ k, values }: { k: K; values?: MessageParams[K] }): ReactNode {
  useLanguage();
  return values ? tRich(k, values as NonNullable<MessageParams[K]>) : t(k, ...([] as unknown as Args<K>));
}

/**
 * True when `key` exists in its (loaded) namespace, for keys built from data
 * (`interests.${id}`). Load the namespace first; unloaded namespaces answer false.
 */
export function isMessageKey(key: string): key is MessageKey {
  const dot = key.indexOf(".");
  const ns = key.slice(0, dot);
  const name = key.slice(dot + 1);
  return loaded[DEFAULT_LANGUAGE]?.[ns]?.[name] !== undefined || loaded[current]?.[ns]?.[name] !== undefined;
}
