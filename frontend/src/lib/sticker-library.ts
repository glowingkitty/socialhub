/**
 * The private sticker library in the web app (docs/specs/stickers.md): the built-in packs plus
 * the account's own and imported packs. Live accounts keep their packs end-to-end encrypted in
 * the shared core (owner records, synced between devices); the demo keeps them in this
 * browser's IndexedDB. Guests have only the built-in packs: creating and importing needs an
 * account, like sending files. Recently used stickers are remembered per device.
 */
import { useSyncExternalStore } from "react";
import { STICKER_PACKS } from "./stickers";
import { REAL_BACKEND } from "./backend/mode";
import {
  STICKER_PX,
  StickerError,
  convertVideoSticker,
  playsVp9Alpha,
  prepareOwnSticker,
  readTgs,
  sniff,
  type PreparedPart,
  type PreparedSticker,
  type StickerFormat,
} from "./sticker-convert";
import type { MessageSticker, OwnMessageSticker } from "./types";

export type StickerPart = "main" | "still" | "anim";

export interface TelegramSource { kind: "telegram"; name: string; title: string; link: string; sticker_type?: string }
export interface OwnSticker {
  id: string;
  packId: string;
  emoji: string;
  format: StickerFormat;
  width: number;
  height: number;
  hasStill: boolean;
  hasAnim: boolean;
}
export interface OwnPack {
  id: string;
  title: string;
  source: { kind: "own" } | TelegramSource;
  /** Send the Telegram link with stickers from this pack (opt-in). */
  share: boolean;
  stickers: OwnSticker[];
}
/** What the picker hands to the chat: a built-in sticker (by id) or one from an own pack. */
export type PickedSticker =
  | { kind: "builtin"; sticker: MessageSticker }
  | { kind: "own"; sticker: OwnSticker; pack: OwnPack; alt: string };

export interface TelegramFile { file_id: string; ticket: string }
export interface TelegramItem extends TelegramFile { format: StickerFormat; emoji: string; width: number; height: number; thumbnail?: TelegramFile }
export interface TelegramSet { name: string; title: string; sticker_type: string; link: string; total: number; truncated: boolean; stickers: TelegramItem[] }

export interface StickerLimits { perPack: number; packs: number; telegramImport: boolean }

/** Where packs are kept: the core (live accounts) or this browser (demo). */
export interface StickerStore {
  /** `false` for guests: built-in packs only. */
  canEdit(): boolean;
  limits(): Promise<StickerLimits>;
  load(): Promise<OwnPack[]>;
  createPack(title: string, source?: TelegramSource): Promise<OwnPack>;
  updatePack(id: string, changes: { title?: string; order?: number; share?: boolean }): Promise<void>;
  reorder(ids: string[]): Promise<void>;
  deletePack(id: string): Promise<void>;
  addSticker(packId: string, sticker: PreparedSticker, emoji: string): Promise<OwnSticker>;
  updateSticker(id: string, changes: { emoji?: string; anim?: PreparedPart }): Promise<void>;
  removeSticker(id: string): Promise<void>;
  bytes(id: string, part: StickerPart): Promise<Blob>;
  telegramSet(link: string): Promise<TelegramSet>;
  telegramFile(file: TelegramFile): Promise<Uint8Array<ArrayBuffer>>;
}

// ---- state ----------------------------------------------------------------------------------

interface State { packs: OwnPack[]; loaded: boolean; error: string | null; recent: string[] }
let state: State = { packs: [], loaded: false, error: null, recent: readRecent() };
const listeners = new Set<() => void>();
function set(next: Partial<State>) {
  state = { ...state, ...next };
  for (const l of listeners) l();
}
export function useStickerLibrary(): State {
  return useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => state,
    () => state,
  );
}
export function stickerLibrary(): State {
  return state;
}

let store: StickerStore | null = null;
let storeLoading: Promise<StickerStore> | null = null;
/** The store for this build: the core in the live build, IndexedDB in the demo. */
export function stickerStore(): Promise<StickerStore> {
  if (store) return Promise.resolve(store);
  storeLoading ??= (REAL_BACKEND ? import("./backend/stickers-real").then((m) => m.realStickerStore) : Promise.resolve(demoStickerStore)).then((s) => (store = s));
  return storeLoading;
}
/** Tests and previews: use another store. */
export function useStickerStore(next: StickerStore) {
  store = next;
  storeLoading = Promise.resolve(next);
  urls.clear();
  set({ packs: [], loaded: false, error: null });
}

// Test builds (VITE_SOCIALHUB_TEST) let specs swap the store, e.g. for a guest's.
if (import.meta.env?.VITE_SOCIALHUB_TEST) (globalThis as { __stickerTest?: unknown }).__stickerTest = { useStickerStore: (s: StickerStore) => useStickerStore(s), demoStickerStore: () => demoStickerStore };

/** Loads (or reloads, for example after another device changed the library) the own packs. */
export async function refreshStickerLibrary(): Promise<void> {
  try {
    const s = await stickerStore();
    const packs = s.canEdit() ? await s.load() : [];
    set({ packs, loaded: true, error: null });
    void convertPending(packs);
  } catch (error) {
    set({ loaded: true, error: stickerErrorText(error) });
  }
}

// ---- recently used (this device) ---------------------------------------------------------

const RECENT_KEY = "socialhub.stickers.recent";
const RECENT_MAX = 24;
function readRecent(): string[] {
  try {
    const v = JSON.parse(globalThis.localStorage?.getItem(RECENT_KEY) ?? "[]");
    return Array.isArray(v) ? v.filter((x): x is string => typeof x === "string").slice(0, RECENT_MAX) : [];
  } catch {
    return [];
  }
}
/** Recent ids: `builtin:<pack/name>` or `own:<sticker id>`. */
export function pickedKey(p: PickedSticker) {
  return p.kind === "builtin" ? `builtin:${p.sticker.id}` : `own:${p.sticker.id}`;
}
export function rememberSticker(p: PickedSticker) {
  const recent = [pickedKey(p), ...state.recent.filter((k) => k !== pickedKey(p))].slice(0, RECENT_MAX);
  try {
    localStorage.setItem(RECENT_KEY, JSON.stringify(recent));
  } catch {
    // Private browsing without storage: recently used lasts for this visit.
  }
  set({ recent });
}
/** The recent stickers that still exist in the library. */
export function recentStickers(packs: OwnPack[], recent: string[]): PickedSticker[] {
  const out: PickedSticker[] = [];
  for (const key of recent) {
    const [kind, id] = [key.slice(0, key.indexOf(":")), key.slice(key.indexOf(":") + 1)];
    if (kind === "builtin") {
      const sticker = STICKER_PACKS.flatMap((p) => p.stickers).find((s) => s.id === id);
      if (sticker) out.push({ kind: "builtin", sticker });
    } else {
      for (const pack of packs) {
        const sticker = pack.stickers.find((s) => s.id === id);
        if (sticker) out.push({ kind: "own", sticker, pack, alt: stickerAlt(sticker, pack) });
      }
    }
  }
  return out;
}
export function stickerAlt(sticker: OwnSticker, pack: OwnPack) {
  return sticker.emoji ? `${sticker.emoji} from ${pack.title}` : `Sticker from ${pack.title}`;
}

// ---- artwork URLs ------------------------------------------------------------------------

const urls = new Map<string, Promise<string>>();
const MIME: Record<StickerFormat, string> = { webp: "image/webp", png: "image/png", apng: "image/apng", gif: "image/gif", tgs: "application/x-tgsticker", webm: "video/webm" };
/** An object URL of a library sticker's part, decrypted once per visit. */
export function stickerUrl(id: string, part: StickerPart): Promise<string> {
  const key = `${id}\u0000${part}`;
  let url = urls.get(key);
  if (!url) {
    url = stickerStore()
      .then((s) => s.bytes(id, part))
      .then((blob) => URL.createObjectURL(blob));
    url.catch(() => urls.delete(key));
    urls.set(key, url);
  }
  return url;
}

/** A library sticker as a StickerView source (decrypted parts, cached per visit). Memoized
 * per sticker so effects keyed on the source don't refetch on every render. */
const sources = new Map<string, { format: StickerFormat; hasStill: boolean; hasAnim: boolean; url: (part: StickerPart) => Promise<string> }>();
export function ownStickerSource(sticker: OwnSticker) {
  const key = `${sticker.id}:${sticker.hasStill}:${sticker.hasAnim}`;
  let source = sources.get(key);
  if (!source) {
    source = { format: sticker.format, hasStill: sticker.hasStill, hasAnim: sticker.hasAnim, url: (part: StickerPart) => stickerUrl(sticker.id, part) };
    sources.set(key, source);
  }
  return source;
}

/** The message a picked own sticker becomes (`own/<id>`; the core attaches its artwork). */
export function ownMessageSticker(picked: Extract<PickedSticker, { kind: "own" }>): MessageSticker {
  const { sticker, pack, alt } = picked;
  const shared = pack.share && pack.source.kind === "telegram" ? { title: pack.source.title, link: pack.source.link } : null;
  return { id: `own/${sticker.id}`, pack: "own", src: "", alt, own: { format: sticker.format, emoji: sticker.emoji, still: sticker.hasStill, anim: sticker.hasAnim, pack: shared, libraryId: sticker.id } };
}

/** A sticker in a chat message as a StickerView source: demo messages draw from the library,
 * received live ones decrypt the message's own attachments. */
const messageSources = new Map<string, { format: StickerFormat; hasStill: boolean; hasAnim: boolean; url: (part: StickerPart) => Promise<string> }>();
export function messageStickerSource(chatId: string, messageId: string, own: OwnMessageSticker) {
  const key = `${chatId}\u0000${messageId}`;
  let source = messageSources.get(key);
  if (!source) {
    const parts = new Map<StickerPart, Promise<string>>();
    source = {
      format: own.format,
      hasStill: own.still,
      hasAnim: own.anim,
      url: (part: StickerPart) => {
        if (own.libraryId) return stickerUrl(own.libraryId, part);
        let url = parts.get(part);
        if (!url) {
          url = (REAL_BACKEND ? import("./backend/stickers-real").then((m) => m.chatStickerBytes(chatId, messageId, part)) : Promise.reject(new StickerError("sticker_part_missing"))).then((blob) => URL.createObjectURL(blob));
          url.catch(() => parts.delete(part));
          parts.set(part, url);
        }
        return url;
      },
    };
    messageSources.set(key, source);
  }
  return source;
}

// ---- editing -------------------------------------------------------------------------------

const ERRORS: Record<string, string> = {
  account_required: "Create an account to make or import sticker packs.",
  invalid_sticker_link: "That isn’t a Telegram sticker link. Paste a link like t.me/addstickers/name, or just the name.",
  not_a_sticker_link: "This Telegram link isn’t a sticker pack. Private chat, group or channel links can’t be imported.",
  sticker_pack_not_found: "No public sticker pack has this name. Check the link and try again.",
  telegram_rate_limited: "Too many imports in a short time. Try again in a few minutes.",
  telegram_busy: "Telegram is busy right now. Try again in a minute.",
  telegram_import_unavailable: "Importing from Telegram isn’t set up on this server yet.",
  telegram_unreachable: "Telegram can’t be reached right now. Try again later.",
  telegram_error: "Telegram sent something unexpected. Try again later.",
  not_a_sticker_file: "This file isn’t a sticker.",
  invalid_ticket: "The import took too long. Start it again.",
  pack_full: "This pack is full.",
  sticker_pack_limit: "You have the most sticker packs you can keep. Delete one to add another.",
  sticker_limit: "You have the most stickers you can keep. Delete some to add more.",
  sticker_storage_limit: "Your sticker storage is full. Delete some packs to add more.",
  sticker_too_large: "This sticker is too large.",
  unsupported_image: "This image type can’t be used for a sticker.",
  unsupported_sticker_type: "This file type can’t be used for a sticker.",
  invalid_pack_title: "Give the pack a name.",
  video_unsupported: "This browser can’t convert video stickers.",
  demo_unavailable: "Telegram import works in the live app.",
};
/** Readable text for a library or import error. */
export function stickerErrorText(error: unknown): string {
  const raw = error instanceof Error ? error.message : String(error);
  const code = raw.replace(/^\d{3}:\s*/, "").trim();
  return ERRORS[code] ?? (/429/.test(raw) ? ERRORS.telegram_rate_limited : "Something went wrong. Try again.");
}

async function edit<T>(f: (s: StickerStore) => Promise<T>): Promise<T> {
  const s = await stickerStore();
  if (!s.canEdit()) throw new StickerError("account_required");
  const result = await f(s);
  await refreshStickerLibrary();
  return result;
}
export const createPack = (title: string) => edit((s) => s.createPack(title));
export const renamePack = (id: string, title: string) => edit((s) => s.updatePack(id, { title }));
export const setPackShare = (id: string, share: boolean) => edit((s) => s.updatePack(id, { share }));
export const reorderPacks = (ids: string[]) => edit((s) => s.reorder(ids));
export const deletePack = (id: string) => edit((s) => s.deletePack(id));
export const removeSticker = (id: string) => edit((s) => s.removeSticker(id));
export const setStickerEmoji = (id: string, emoji: string) => edit((s) => s.updateSticker(id, { emoji }));

export interface Progress { done: number; total: number; failed: { label: string; reason: string }[] }

/** Adds images from this device to an own pack, one at a time, reporting failures per file. */
export async function addImages(packId: string, files: File[], onProgress: (p: Progress) => void): Promise<Progress> {
  const s = await stickerStore();
  if (!s.canEdit()) throw new StickerError("account_required");
  const limits = await s.limits();
  const progress: Progress = { done: 0, total: files.length, failed: [] };
  onProgress({ ...progress });
  for (const file of files) {
    try {
      const pack = state.packs.find((p) => p.id === packId);
      if (pack && pack.stickers.length + progress.done - progress.failed.length >= limits.perPack) throw new StickerError("pack_full");
      await s.addSticker(packId, await prepareOwnSticker(file), "");
    } catch (error) {
      progress.failed.push({ label: file.name || "Image", reason: stickerErrorText(error) });
    }
    progress.done++;
    onProgress({ ...progress, failed: [...progress.failed] });
  }
  await refreshStickerLibrary();
  return progress;
}

/** A Telegram pack, ready to import: looked up through the server's Bot API helper. */
export async function lookUpTelegramPack(link: string): Promise<TelegramSet> {
  const s = await stickerStore();
  if (!s.canEdit()) throw new StickerError("account_required");
  return s.telegramSet(link);
}

/**
 * Imports a looked-up Telegram pack into a new own pack: every file is fetched, checked and,
 * for video stickers, converted on this device, then stored encrypted. Items that fail are
 * listed; the rest are kept. The pack keeps its title and link as attribution.
 */
export async function importTelegramPack(set: TelegramSet, onProgress: (p: Progress) => void, signal?: AbortSignal): Promise<{ pack: OwnPack; progress: Progress }> {
  const s = await stickerStore();
  if (!s.canEdit()) throw new StickerError("account_required");
  const pack = await s.createPack(set.title, { kind: "telegram", name: set.name, title: set.title, link: set.link, sticker_type: set.sticker_type });
  const progress: Progress = { done: 0, total: set.stickers.length, failed: [] };
  onProgress({ ...progress });
  for (const [index, item] of set.stickers.entries()) {
    if (signal?.aborted) break;
    try {
      await s.addSticker(pack.id, await telegramSticker(s, item), item.emoji);
    } catch (error) {
      progress.failed.push({ label: `${item.emoji || "Sticker"} ${index + 1}`, reason: stickerErrorText(error) });
    }
    progress.done++;
    onProgress({ ...progress, failed: [...progress.failed] });
  }
  await refreshStickerLibrary();
  return { pack: state.packs.find((p) => p.id === pack.id) ?? pack, progress };
}

async function telegramSticker(s: StickerStore, item: TelegramItem): Promise<PreparedSticker> {
  const bytes = await s.telegramFile(item);
  const format = sniff(bytes);
  if (!format || format !== item.format) throw new StickerError("not_a_sticker_file");
  const blob = new Blob([bytes], { type: MIME[format] });
  const thumb = item.thumbnail ? await s.telegramFile(item.thumbnail).catch(() => null) : null;
  const still = thumb && sniff(thumb) === "webp" ? { blob: new Blob([thumb], { type: "image/webp" }), width: 128, height: 128 } : undefined;
  const main = { blob, width: item.width || STICKER_PX, height: item.height || STICKER_PX };
  if (format === "tgs") {
    await readTgs(bytes);
    return { main, format, still };
  }
  if (format === "webm") {
    // Safari can't show VP9 alpha: convert here when this browser can, else keep the thumbnail
    // and let a later visit from a browser that can convert it add the animation.
    const converted = await convertVideoSticker(blob).catch(() => null);
    return converted ? { main, format, still: converted.still, anim: converted.anim } : { main, format, still };
  }
  return { main, format };
}

/** Video stickers imported on Safari get their animated PNG from the next capable browser. */
let converting = false;
async function convertPending(packs: OwnPack[]) {
  if (converting || !playsVp9Alpha()) return;
  const pending = packs.flatMap((p) => p.stickers).filter((s) => s.format === "webm" && !s.hasAnim);
  if (!pending.length) return;
  converting = true;
  try {
    const s = await stickerStore();
    for (const sticker of pending.slice(0, 40)) {
      try {
        const { anim } = await convertVideoSticker(await s.bytes(sticker.id, "main"));
        await s.updateSticker(sticker.id, { anim });
      } catch {
        // Stays with its first frame; tried again on the next visit.
      }
    }
  } finally {
    converting = false;
  }
}

// ---- demo store (this browser) -----------------------------------------------------------

const DB = "socialhub-stickers";
function db(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB, 2);
    request.onupgradeneeded = () => {
      for (const name of ["packs", "stickers"]) {
        if (request.result.objectStoreNames.contains(name)) request.result.deleteObjectStore(name);
        request.result.createObjectStore(name, { keyPath: "id" });
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}
async function tx<T>(names: string[], mode: IDBTransactionMode, f: (stores: IDBObjectStore[]) => IDBRequest<T> | void): Promise<T | undefined> {
  const d = await db();
  return new Promise((resolve, reject) => {
    const t = d.transaction(names, mode);
    const r = f(names.map((n) => t.objectStore(n)));
    t.oncomplete = () => resolve(r ? r.result : undefined);
    t.onerror = () => reject(t.error ?? new Error("storage_failed"));
    t.onabort = () => reject(t.error ?? new Error("storage_failed"));
  });
}
interface DemoPack { id: string; title: string; order: number; source: OwnPack["source"]; share: boolean }
/** Parts are kept as bytes plus type: WebKit (Safari private browsing, Playwright) can't store Blobs. */
interface DemoPart { bytes: ArrayBuffer; type: string }
interface DemoSticker { id: string; packId: string; order: number; emoji: string; format: StickerFormat; width: number; height: number; main: DemoPart; still?: DemoPart; anim?: DemoPart }
async function demoPart(blob: Blob | undefined): Promise<DemoPart | undefined> {
  return blob ? { bytes: await blob.arrayBuffer(), type: blob.type } : undefined;
}
const uid = () => crypto.randomUUID();

/** Demo packs live in IndexedDB; the Telegram helper is `/__demo/telegram/…` (mocked in tests). */
export const demoStickerStore: StickerStore = {
  canEdit: () => true,
  limits: async () => ({ perPack: 120, packs: 100, telegramImport: true }),
  async load() {
    const packs = ((await tx<DemoPack[]>(["packs"], "readonly", ([p]) => p.getAll())) ?? []).sort((a, b) => a.order - b.order);
    const stickers = ((await tx<DemoSticker[]>(["stickers"], "readonly", ([s]) => s.getAll())) ?? []).sort((a, b) => a.order - b.order);
    return packs.map((p) => ({
      id: p.id,
      title: p.title,
      source: p.source,
      share: p.share,
      stickers: stickers.filter((s) => s.packId === p.id).map((s) => ({ id: s.id, packId: s.packId, emoji: s.emoji, format: s.format, width: s.width, height: s.height, hasStill: !!s.still, hasAnim: !!s.anim })),
    }));
  },
  async createPack(title, source) {
    const clean = title.trim().slice(0, 64);
    if (!clean) throw new StickerError("invalid_pack_title");
    const count = ((await tx<DemoPack[]>(["packs"], "readonly", ([p]) => p.getAll())) ?? []).length;
    const pack: DemoPack = { id: uid(), title: clean, order: count + 1, source: source ?? { kind: "own" }, share: false };
    await tx(["packs"], "readwrite", ([p]) => p.put(pack));
    return { ...pack, stickers: [] };
  },
  async updatePack(id, changes) {
    const pack = await tx<DemoPack>(["packs"], "readonly", ([p]) => p.get(id));
    if (!pack) throw new StickerError("sticker_pack_not_found");
    const title = changes.title?.trim().slice(0, 64);
    if (changes.title !== undefined && !title) throw new StickerError("invalid_pack_title");
    await tx(["packs"], "readwrite", ([p]) => p.put({ ...pack, ...(title ? { title } : {}), ...(changes.order !== undefined ? { order: changes.order } : {}), ...(changes.share !== undefined ? { share: changes.share } : {}) }));
  },
  async reorder(ids) {
    for (const [index, id] of ids.entries()) await this.updatePack(id, { order: index + 1 });
  },
  async deletePack(id) {
    const stickers = ((await tx<DemoSticker[]>(["stickers"], "readonly", ([s]) => s.getAll())) ?? []).filter((s) => s.packId === id);
    await tx(["packs", "stickers"], "readwrite", ([p, s]) => {
      p.delete(id);
      for (const st of stickers) s.delete(st.id);
    });
  },
  async addSticker(packId, prepared, emoji) {
    const all = ((await tx<DemoSticker[]>(["stickers"], "readonly", ([s]) => s.getAll())) ?? []).filter((s) => s.packId === packId);
    if (all.length >= 120) throw new StickerError("pack_full");
    const sticker: DemoSticker = { id: uid(), packId, order: all.length + 1, emoji, format: prepared.format, width: prepared.main.width, height: prepared.main.height, main: (await demoPart(prepared.main.blob))!, still: await demoPart(prepared.still?.blob), anim: await demoPart(prepared.anim?.blob) };
    await tx(["stickers"], "readwrite", ([s]) => s.put(sticker));
    return { id: sticker.id, packId, emoji, format: sticker.format, width: sticker.width, height: sticker.height, hasStill: !!sticker.still, hasAnim: !!sticker.anim };
  },
  async updateSticker(id, changes) {
    const sticker = await tx<DemoSticker>(["stickers"], "readonly", ([s]) => s.get(id));
    if (!sticker) throw new StickerError("sticker_not_found");
    const anim = await demoPart(changes.anim?.blob);
    await tx(["stickers"], "readwrite", ([s]) => s.put({ ...sticker, ...(changes.emoji !== undefined ? { emoji: changes.emoji } : {}), ...(anim ? { anim } : {}) }));
  },
  async removeSticker(id) {
    await tx(["stickers"], "readwrite", ([s]) => s.delete(id));
  },
  async bytes(id, part) {
    const sticker = await tx<DemoSticker>(["stickers"], "readonly", ([s]) => s.get(id));
    const stored = sticker?.[part];
    if (!stored) throw new StickerError("sticker_part_missing");
    return new Blob([stored.bytes], { type: stored.type });
  },
  async telegramSet(link) {
    const name = telegramPackName(link);
    const response = await fetch(`/__demo/telegram/sets/${encodeURIComponent(name)}`);
    if (!response.headers.get("content-type")?.includes("json")) throw new StickerError("demo_unavailable");
    const body = await response.json();
    if (!response.ok) throw new StickerError(String(body.detail ?? "telegram_error"));
    return body as TelegramSet;
  },
  async telegramFile(file) {
    const response = await fetch(`/__demo/telegram/files/${encodeURIComponent(file.file_id)}?ticket=${encodeURIComponent(file.ticket)}`);
    if (!response.ok || response.headers.get("content-type")?.includes("html")) throw new StickerError("not_a_sticker_file");
    return new Uint8Array(await response.arrayBuffer());
  },
};

/**
 * The pack name from a pasted link, as the core parses it (`telegram_pack_name`); the demo
 * build has no core, so the same rules are repeated here for it only.
 */
export function telegramPackName(input: string): string {
  const raw = input.trim();
  let name = raw;
  const tg = /^tg:\/\/add(?:stickers|emoji)\?set=(.*)$/i.exec(raw);
  if (tg) name = tg[1];
  else if (/t\.me\/|telegram\.me\/|:\/\//i.test(raw)) {
    const path = raw.replace(/^[a-z]+:\/\//i, "");
    const [host, kind, value = ""] = path.split(/[/?#]/);
    if (!/^(www\.)?(t|telegram)\.me$/i.test(host)) throw new StickerError("invalid_sticker_link");
    if (!/^add(stickers|emoji)$/i.test(kind ?? "")) throw new StickerError("not_a_sticker_link");
    name = value;
  }
  if (!/^[A-Za-z][A-Za-z0-9_]{0,63}$/.test(name)) throw new StickerError("invalid_sticker_link");
  return name;
}
