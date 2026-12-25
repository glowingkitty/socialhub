/**
 * Cross-posting public posts to the author's other social media through Buffer
 * (docs/specs/crossposting.md). Presentation state only: the Buffer connection (key, channels,
 * defaults, mode), the per-platform limit checks and sending live in the shared Rust core
 * (`crosspost.rs`), reached through `backend().crosspost`. The key goes into the core once and
 * never comes back out: the UI sees only its last four characters.
 *
 * The Apple app mirrors this in `SocialHubKit/Crosspost.swift`.
 */
import { backend } from "./backend";
import { errorCode } from "./backend/errors";
import { observable } from "./store";
import { language, t } from "./i18n";
import { locale } from "./i18n/format";

export type BufferService = "bluesky" | "facebook" | "instagram" | "linkedin" | "mastodon" | "threads" | "twitter" | string;

export interface BufferChannel {
  id: string;
  organization_id: string;
  account_id?: string;
  account_hint?: string;
  service: BufferService;
  type?: string | null;
  name?: string | null;
  handle?: string | null;
  avatar?: string | null;
  disconnected?: boolean;
  locked?: boolean;
  paused?: boolean;
  /** Instagram personal profiles and Facebook groups: Buffer reminds you to publish by hand. */
  notification_only?: boolean;
  max_characters?: number | null;
  /** SocialHub can post to this kind of channel. */
  supported?: boolean;
}

export type CrosspostMode = "now" | "queue";

export type CrosspostProvider = "buffer" | "discord" | "telegram";

export interface BufferAccount {
  id: string;
  key_hint: string;
  provider?: CrosspostProvider;
  name?: string | null;
}

/** The connection as the core shows it (never the key). */
export interface BufferView {
  connected: boolean;
  key_hint?: string;
  accounts?: BufferAccount[];
  channels?: BufferChannel[];
  defaults?: string[];
  mode?: CrosspostMode;
  connected_at?: string | null;
  checked_at?: string | null;
}

export interface CrosspostProblem {
  level: "block" | "warn";
  text: string;
  constraint?: "text" | "needs_media";
  attachment?: number;
  /** Text too long: the platform's limit, how many characters are over, and the UTF-16 offset
   * in the text where the part that doesn't fit starts (core `overflow_start`). */
  limit?: number;
  over_by?: number;
  over_from?: number | null;
}

export interface CrosspostAttachment {
  kind: "image" | "video";
  mime: string;
  size: number;
  duration?: number;
}

export type CrosspostStatus = "pending" | "sending" | "sent" | "queued" | "failed";
/** One channel's result on a post (author only). */
export interface Crosspost {
  channel_id: string;
  service: BufferService;
  label: string;
  mode: CrosspostMode;
  status: CrosspostStatus;
  message?: string | null;
  /** `sending` without Buffer's confirmation: the server looks the post up; no retry until then. */
  checking?: boolean;
  url?: string | null;
  due_at?: string | null;
  updated_at?: string | null;
}

export interface CrosspostResult { crossposts: Crosspost[]; waiting?: boolean }

export interface CrosspostBackend {
  get(): Promise<BufferView>;
  connect(key: string, provider?: CrosspostProvider, target?: string): Promise<BufferView>;
  refresh(id?: string): Promise<BufferView>;
  choose(choice: { defaults?: string[]; mode?: CrosspostMode }): Promise<BufferView>;
  disconnect(id?: string): Promise<BufferView>;
  /** What each channel would refuse: `{channel id: problems}`. `media`: `image` or `video` per attachment. */
  check(channels: string[], text: string, media: (CrosspostAttachment | string)[]): Promise<Record<string, CrosspostProblem[]>>;
  /** After a public post is published (or while it waits for review). */
  send(postId: string, channels: string[], mode: CrosspostMode): Promise<CrosspostResult>;
  retry(postId: string, channels: string[]): Promise<CrosspostResult>;
  /** Send cross-posts whose post was published since (held for review, app closed). */
  resume(): Promise<{ sent: string[]; results?: Record<string, Crosspost[]> }>;
}

/** Display names of Buffer's services (presentation only). */
export const SERVICE_NAMES: Record<string, string> = {
  buffer: "Buffer", discord: "Discord", telegram: "Telegram",
  bluesky: "Bluesky", facebook: "Facebook", instagram: "Instagram", linkedin: "LinkedIn",
  mastodon: "Mastodon", threads: "Threads", twitter: "X", pinterest: "Pinterest", youtube: "YouTube",
  tiktok: "TikTok", googlebusiness: "Google Business", substack: "Substack", startPage: "Start Page", whatsapp: "WhatsApp",
};
export const isDirect = (service: string) => service === "discord" || service === "telegram";
export const serviceName = (service: string) => SERVICE_NAMES[service] ?? service;
export const channelName = (channel: BufferChannel) => channel.name || channel.handle || serviceName(channel.service);
/** Channels the author can choose. */
export const usable = (channel: BufferChannel) => !!channel.supported && !channel.disconnected && !channel.locked;

export const BUFFER_KEY_URL = "https://publish.buffer.com/settings/api";

/** The account's Buffer connection, once loaded (null: unknown or not available). */
export const bufferState = observable<{ view: BufferView | null }>({ view: null });

export function crosspostApi(): CrosspostBackend | undefined {
  return backend().crosspost;
}

let lastResume = 0;
let listening = false;
/** Send cross-posts whose post was published meanwhile (at most every two minutes). */
function resumeSoon(api: CrosspostBackend) {
  if (!bufferState.view?.connected || Date.now() - lastResume < 120_000) return;
  lastResume = Date.now();
  void api.resume().then(({ results }) => {
    Object.assign(crosspostResults, results ?? {});
  }).catch(() => {});
}

/**
 * After signing in: the synced connection; then send cross-posts that waited for publishing
 * (held for review, the paid-partnership answer, or the app closed meanwhile), and again
 * whenever the app comes back to the foreground.
 */
export async function syncBuffer(api = crosspostApi()) {
  if (!api) return;
  try {
    bufferState.view = await api.get();
    lastResume = 0;
    resumeSoon(api);
  } catch {
    bufferState.view = null;
  }
  if (!listening && typeof document !== "undefined") {
    listening = true;
    const resumeVisible = () => {
      const current = crosspostApi();
      if (document.visibilityState === "visible" && current) resumeSoon(current);
    };
    document.addEventListener("visibilitychange", resumeVisible);
    window.setInterval(resumeVisible, 120_000);
  }
}

/**
 * A pasted or typed Buffer API key cleaned up: surrounding whitespace, line breaks and quotes go
 * (copied keys often carry them). The shared core checks the same format again before sending.
 */
export function cleanKey(raw: string): string {
  return raw.trim().replace(/^["'“”‘’]+|["'“”‘’]+$/g, "").trim();
}

/** Why a cleaned key can't be a Buffer API key (core `api_key`: 8–512 visible characters), or "". */
export function keyProblem(key: string): string {
  if (!key) return "";
  if (/\s/.test(key)) return t("crosspost.keyHasSpaces");
  if (!/^[\x21-\x7e]+$/.test(key)) return t("crosspost.keyBadChars");
  if (key.length < 8) return t("crosspost.keyTooShort");
  if (key.length > 512) return t("crosspost.keyTooLong");
  return "";
}

/** A sentence for a failed Buffer action. */
export function bufferError(error: unknown, fallback = t("crosspost.errorReach")): string {
  const code = errorCode(error);
  if (code.includes("buffer_key_invalid")) return t("crosspost.errorKeyInvalid");
  if (code.includes("buffer_key_scope")) return t("crosspost.errorKeyScope");
  if (code.includes("buffer_rate_limited")) return t("crosspost.errorRateLimitedBuffer");
  if (code.includes("buffer_account_limit")) return t("crosspost.errorAccountLimit");
  if (code.includes("crosspost_destination_invalid")) return t("crosspost.errorDirectCredential");
  if (code.includes("crosspost_destination_now_only")) return t("crosspost.errorDirectNowOnly");
  if (code.includes("crosspost_destination_rate_limited")) return t("crosspost.errorDirectRateLimited");
  if (code.includes("buffer_not_connected")) return t("crosspost.errorNotConnected");
  if (code.includes("account_required")) return t("crosspost.errorAccountRequired");
  if (code.includes("crosspost_public_only")) return t("crosspost.errorPublicOnly");
  if (code.includes("rate_limited")) return t("crosspost.errorRateLimited");
  return fallback;
}

/** Row labels are stored as "Platform · account". Older posts may only have a display name. */
export function accountLabel(row: Crosspost): string {
  const platform = serviceName(row.service);
  const prefix = `${platform} · `;
  const label = row.label.trim();
  return label === platform || label === row.service ? "" : label.startsWith(prefix) ? label.slice(prefix.length) : label;
}

/** Delivery detail only while publication is incomplete or failed. */
export function statusText(result: Crosspost): string | undefined {
  switch (result.status) {
    case "sent": return;
    case "queued": return result.message ?? (result.due_at
      ? t("crosspost.statusQueuedFor", { date: new Date(result.due_at).toLocaleString(language() === "en" ? "en-GB" : locale(), { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }) })
      : t(result.mode === "now" ? "crosspost.statusPublishing" : "crosspost.statusQueued"));
    case "failed": return result.message ? t("crosspost.statusFailedReason", { reason: result.message }) : t("crosspost.statusFailed");
    case "sending": return !result.checking ? t("crosspost.statusSending")
      : result.message ? t("crosspost.statusCheckingReason", { reason: result.message }) : t("crosspost.statusChecking");
    default: return t("crosspost.statusWaiting");
  }
}

/** Results that arrived since a post was loaded (the composer's send, a retry), by post id. */
export const crosspostResults = observable<Record<string, Crosspost[]>>({});

/** Send a just-published public post to Buffer in the background and say how it went. */
export async function sendCrossposts(
  api: CrosspostBackend,
  postId: string,
  channels: string[],
  mode: CrosspostMode,
  tell: (message: string) => void,
) {
  try {
    const result = await api.send(postId, channels, mode);
    crosspostResults[postId] = result.crossposts;
    if (result.waiting) {
      tell(t("crosspost.sendWaiting"));
      return;
    }
    const failed = result.crossposts.filter((row) => row.status === "failed").length;
    const pending = result.crossposts.filter((row) => row.status === "queued" && row.mode === "now").length;
    const waiting = result.crossposts.some((row) => row.status === "pending" || row.status === "sending");
    const count = result.crossposts.length;
      const direct = result.crossposts.some((row) => isDirect(row.service));
    const checking = result.crossposts.some((row) => row.checking);
    tell(checking ? t("crosspost.sendChecking") : waiting ? t("crosspost.sendSomeWaiting") : failed
      ? t(direct ? "crosspost.sendFailedDirect" : "crosspost.sendFailed", { total: count, failed })
      : pending ? t("crosspost.sendPublishing")
      : t(direct ? "crosspost.sendDirect" : mode === "queue" ? "crosspost.sendQueued" : "crosspost.sendSent", { count }));
  } catch (error) {
    tell(bufferError(error, t("crosspost.sendError")));
  }
}
