import { askedToMeet } from "./link-chats";
/**
 * Media sync on the web (docs/specs/media-sync.md): the browser registers itself as a non-native
 * device, learns whether the account has a native app, keeps the auto-download settings of this
 * browser and asks the core's `media_policy` whether an item loads by itself.
 *
 * The decisions live in the shared core (`media_policy`, `media_device_seen`, `media_request`);
 * this module only caches their answers for rendering. The demo (fixtures build) has no core: it
 * answers with fixture values below, clearly marked, so every state can be shown and tested.
 * Apple: `AppModel+MediaSync.swift`, SocialHubKit `MediaSyncLogic.swift`.
 */
import { backend } from "./backend";
import { REAL_BACKEND } from "./backend/mode";
import { demo } from "./demo";
import { t } from "#lib/i18n";
import { isPdf } from "./chat-files";
import { isGroup } from "./group-chats";
import { changed, observable } from "./store";
import type { AutoDownloadSettings, AutoDownloadType } from "./backend/types";
import type { ChatMedia, Conversation, Message } from "./types";

export type { AutoDownloadSettings, AutoDownloadType };
/** How long the server keeps chat media at most (server `CHAT_RETENTION_DAYS`). */
export const SERVER_RETENTION_DAYS = 30;
/** Larger files always wait for a tap (core `BIG_FILE`). */
export const BIG_FILE_BYTES = 100 * 1024 * 1024;
/** Labels are message keys (`t(labelKey)`). */
export const AUTO_DOWNLOAD_TYPES: { id: AutoDownloadType; labelKey: "settings.mediaVoice" | "settings.mediaPhotos" | "settings.mediaVideos" | "settings.mediaFiles" }[] = [
  { id: "voice", labelKey: "settings.mediaVoice" },
  { id: "photo", labelKey: "settings.mediaPhotos" },
  { id: "video", labelKey: "settings.mediaVideos" },
  { id: "file", labelKey: "settings.mediaFiles" },
];

/**
 * The demo's stand-in for the core's `default_settings` (fixtures build only; accounts read the
 * defaults from `media_policy`).
 */
const DEMO_DEFAULTS: AutoDownloadSettings = {
  voice: { wifi: true, cellular: true },
  photo: { wifi: true, cellular: true },
  video: { wifi: true, cellular: false },
  file: { wifi: true, cellular: false },
};

// ---- demo mode ----------------------------------------------------------------------------

const DEMO_KEY = "socialhub-media-demo";
export type MediaDemo = "web-only" | "native";
/**
 * The demo's media-sync fixtures (`?media-demo` or `?media-demo=native` in the URL, remembered in
 * this browser; `?media-demo=off` ends it): generated chat photos, a link chat from someone you
 * haven't met, and the web-only or native-app account state. Off by default, so the regular demo
 * and its tests stay as they are.
 */
export function mediaDemo(): MediaDemo | null {
  if (REAL_BACKEND || typeof window === "undefined") return null;
  try {
    const param = new URLSearchParams(location.search).get("media-demo");
    if (param === "off") localStorage.removeItem(DEMO_KEY);
    else if (param != null) localStorage.setItem(DEMO_KEY, param === "native" ? "native" : "web-only");
    const saved = localStorage.getItem(DEMO_KEY);
    return saved === "native" || saved === "web-only" ? saved : null;
  } catch {
    return null;
  }
}

// ---- this browser as a device -------------------------------------------------------------

export const mediaSync = observable({
  /** The account has a native app (iPhone, iPad, Mac); null until known (or the plain demo). */
  native: null as boolean | null,
});

/** After sign-in: register this browser (`media_device_seen`, once a day) and keep `native`. */
export async function registerMediaDevice() {
  const sync = backend().chats?.mediaSync;
  if (!sync) return;
  try {
    mediaSync.native = (await sync.deviceSeen()).native;
  } catch {
    // Offline or an older server: the line stays hidden until the next sign-in or reload.
  }
}
{
  const demoMode = mediaDemo();
  if (demoMode) mediaSync.native = demoMode === "native";
}

// ---- auto-download settings (per browser) -------------------------------------------------

const SETTINGS_KEY = "socialhub-media-autodownload-v1";
function loadSettings(): Partial<AutoDownloadSettings> {
  try {
    const saved = JSON.parse(localStorage.getItem(SETTINGS_KEY) ?? "{}") as Record<string, { wifi?: unknown; cellular?: unknown }>;
    const out: Partial<AutoDownloadSettings> = {};
    for (const { id } of AUTO_DOWNLOAD_TYPES) {
      const entry = saved[id];
      if (entry && typeof entry.wifi === "boolean" && typeof entry.cellular === "boolean") out[id] = { wifi: entry.wifi, cellular: entry.cellular };
    }
    return out;
  } catch {
    return {};
  }
}

export const autoDownload = observable({
  /** This browser's choices (only the types changed from the defaults are needed). */
  settings: loadSettings(),
  /** The core's defaults (the demo's stand-in until an account answers). */
  defaults: DEMO_DEFAULTS as AutoDownloadSettings,
});

/** The settings in effect: this browser's choice, else the default. */
export function effectiveSettings(): AutoDownloadSettings {
  const out = {} as AutoDownloadSettings;
  for (const { id } of AUTO_DOWNLOAD_TYPES) {
    const own = autoDownload.settings[id];
    const fallback = autoDownload.defaults[id];
    out[id] = { wifi: own?.wifi ?? fallback.wifi, cellular: own?.cellular ?? fallback.cellular };
  }
  return out;
}

export function setAutoDownload(type: AutoDownloadType, network: "wifi" | "cellular", on: boolean) {
  const next = effectiveSettings();
  next[type] = { ...next[type], [network]: on };
  autoDownload.settings = next;
  try {
    localStorage.setItem(SETTINGS_KEY, JSON.stringify(next));
  } catch {
    // Kept for this page only.
  }
  policies.clear();
}

/** Ask the core for its defaults once (accounts); the demo keeps its stand-in. */
let defaultsAsked = false;
export function loadAutoDownloadDefaults() {
  const sync = backend().chats?.mediaSync;
  if (!sync || defaultsAsked) return;
  defaultsAsked = true;
  void sync.policy({ kind: "image", size: 0, network: "wifi", settings: {}, known: true })
    .then(({ defaults }) => { if (defaults) autoDownload.defaults = defaults; })
    .catch(() => { defaultsAsked = false; });
}

// ---- policy -------------------------------------------------------------------------------

type Connection = { type?: string; saveData?: boolean };
/** The network as the core names it: from `navigator.connection` where offered, else Wi-Fi. */
export function currentNetwork(): "wifi" | "cellular" | "offline" {
  if (typeof navigator === "undefined") return "wifi";
  if (navigator.onLine === false) return "offline";
  const connection = (navigator as Navigator & { connection?: Connection }).connection;
  return connection?.type === "cellular" ? "cellular" : "wifi";
}

/**
 * Whether the chat is with someone you know: not a message request, and not a profile-link chat
 * with someone you haven't met (docs/specs/media-sync.md "Unknown senders"). Groups are known.
 */
export function chatKnown(chat: Conversation): boolean {
  if (chat.request) return false;
  if (isGroup(chat) || !chat.link) return true;
  const id = chat.personIds[0];
  return chat.met === true || askedToMeet(id) || demo.people.some((person) => person.id === id && person.connected);
}

const itemKey = (chat: string, message: string, index: number) => `${chat}/${message}/${index}`;
/** Items you tapped "Tap to download" on (this page). */
const tapped = new Set<string>();
const policies = new Map<string, "auto" | "tap">();
const asking = new Set<string>();

/**
 * The demo's stand-in for the core's `media_policy` (fixtures build only, where no core runs);
 * accounts always ask the core.
 */
function demoPolicy(kind: string, size: number, network: string, settings: AutoDownloadSettings, known: boolean): "auto" | "tap" {
  if (!known || network === "offline" || size > BIG_FILE_BYTES) return "tap";
  if (kind === "pdf_preview") return "auto";
  const type: AutoDownloadType = kind === "audio" ? "voice" : kind === "image" ? "photo" : kind === "video" ? "video" : "file";
  return settings[type][network === "wifi" ? "wifi" : "cellular"] ? "auto" : "tap";
}

/**
 * Whether one item of a message loads by itself: "auto", "tap" (blurred with a download button),
 * or "pending" while the core answers. Own messages, timed media and items you tapped always load.
 */
export function mediaPolicy(chat: Conversation, message: Message, index: number, documentPreview = false): "auto" | "tap" | "pending" {
  const item: ChatMedia | undefined = message.media?.[index];
  if (!item || message.authorId === "me" || message.expiry || message.upload || item.local || item.stored) return "auto";
  if (tapped.has(itemKey(chat.id, message.id, index))) return "auto";
  const known = chatKnown(chat);
  const network = currentNetwork();
  const settings = effectiveSettings();
  const kind = !documentPreview ? item.kind : isPdf(item.filename, item.mime) ? "pdf_preview" : "image";
  const size = documentPreview ? 0 : item.size ?? 0;
  const sync = backend().chats?.mediaSync;
  if (!sync) return demoPolicy(kind, size, network, settings, known);
  const cacheKey = `${kind}|${size > BIG_FILE_BYTES}|${network}|${known}`;
  const cached = policies.get(cacheKey);
  if (cached) return cached;
  if (!asking.has(cacheKey)) {
    asking.add(cacheKey);
    void sync.policy({ kind, size, network, settings, known })
      .then(({ policy }) => policies.set(cacheKey, policy), () => policies.set(cacheKey, known ? "auto" : "tap"))
      .finally(() => { asking.delete(cacheKey); changed(); });
  }
  return "pending";
}

/** "Tap to download": this item loads now, whatever the policy. */
export function allowMedia(chat: Conversation, message: Message, index: number) {
  tapped.add(itemKey(chat.id, message.id, index));
  changed();
}

// ---- web-only line ------------------------------------------------------------------------

/** Whole days the server still keeps a message's media (30 − days since sent, at least 0). */
export function daysLeft(sentAt: string | undefined, now = Date.now()): number | null {
  const sent = sentAt ? Date.parse(sentAt) : NaN;
  if (!Number.isFinite(sent)) return null;
  return Math.max(0, SERVER_RETENTION_DAYS - Math.floor((now - sent) / 86_400_000));
}

/** "Available for 12 more days · Get the app to keep it" (web-only accounts). */
export function availabilityLine(days: number): string {
  return days <= 0 ? t("mediaSync.availableUntilToday") : t("mediaSync.availableDays", { count: days });
}

/** Whether a message shows the web-only line: photos/videos, no timer, the account has no app. */
export function showsAvailability(message: Message, native = mediaSync.native): boolean {
  return native === false && !message.expiry && !message.upload
    && !!message.media?.some((item) => item.kind === "image" || item.kind === "video") && daysLeft(message.sentAt) != null;
}

const NOTE_KEY = "socialhub-media-keep-note-v1";
export const keepNote = observable({
  dismissed: (() => {
    try {
      return localStorage.getItem(NOTE_KEY) === "1";
    } catch {
      return false;
    }
  })(),
});
export function dismissKeepNote() {
  keepNote.dismissed = true;
  try {
    localStorage.setItem(NOTE_KEY, "1");
  } catch {
    // Shown again next visit.
  }
}
