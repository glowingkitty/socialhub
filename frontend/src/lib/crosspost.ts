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
  if (/\s/.test(key)) return "This doesn’t look like a Buffer API key: it has spaces or line breaks in it. Copy just the key.";
  if (!/^[\x21-\x7e]+$/.test(key)) return "This doesn’t look like a Buffer API key: it has characters a key doesn’t use. Copy just the key.";
  if (key.length < 8) return "This key is too short. Copy the whole key from Buffer.";
  if (key.length > 512) return "This is too long for a Buffer API key. Copy just the key.";
  return "";
}

/** A sentence for a failed Buffer action. */
export function bufferError(error: unknown, fallback = "Couldn’t reach Buffer. Try again."): string {
  const code = errorCode(error);
  if (code.includes("buffer_key_invalid")) return "Buffer didn’t accept this API key. Check that you copied the whole key.";
  if (code.includes("buffer_key_scope")) return "This key lacks a permission. Create a key with the posts, assets and account permissions.";
  if (code.includes("buffer_rate_limited")) return "Buffer’s request limit is reached. Try again in a few minutes.";
  if (code.includes("buffer_account_limit")) return "You can connect up to five accounts or channels.";
  if (code.includes("crosspost_destination_invalid")) return "Check the webhook URL or bot token and channel’s posting permissions.";
  if (code.includes("crosspost_destination_now_only")) return "Discord and Telegram require Post immediately in Connected accounts.";
  if (code.includes("crosspost_destination_rate_limited")) return "This service is rate limiting the channel. Try again in a few minutes.";
  if (code.includes("buffer_not_connected")) return "Connect Buffer in Settings → Connected accounts first.";
  if (code.includes("account_required")) return "Buffer needs a SocialHub account.";
  if (code.includes("crosspost_public_only")) return "Only public posts can be sent to Buffer.";
  if (code.includes("rate_limited")) return "Too many requests. Try again in a minute.";
  return fallback;
}

/** "Queued for 6 Dec, 09:00", "Sent", "Failed: …" for one result. */
export function statusText(result: Crosspost): string {
  switch (result.status) {
    case "sent": if (isDirect(result.service)) return "Sent";
      return result.mode === "now" ? "Sent to Buffer to post now" : "Sent";
    case "queued": return result.message ?? (result.due_at
      ? `In your Buffer queue for ${new Date(result.due_at).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" })}`
      : result.mode === "now" ? "Buffer is publishing this post…" : "In your Buffer queue");
    case "failed": return result.message ? `Failed: ${result.message}` : "Failed";
    case "sending": return "Sending…";
    default: return "Waiting until your post is published";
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
      tell("Your post will be cross-posted once it’s published.");
      return;
    }
    const failed = result.crossposts.filter((row) => row.status === "failed").length;
    const pending = result.crossposts.filter((row) => row.status === "queued" && row.mode === "now").length;
    const waiting = result.crossposts.some((row) => row.status === "pending" || row.status === "sending");
    const count = result.crossposts.length;
    const channelsText = `${count} ${count === 1 ? "channel" : "channels"}`;
    const direct = result.crossposts.some((row) => isDirect(row.service));
    tell(waiting ? "Some channels are still waiting. See your post for the results." : failed
      ? `${direct ? "" : "Buffer: "}${failed} of ${channelsText} failed. See your post to retry.`
      : pending ? "Buffer is publishing your post. See your post for the result."
      : direct ? `Sent to ${channelsText}.` : mode === "queue" ? `Added to your Buffer queue for ${channelsText}.` : `Sent to Buffer for ${channelsText}.`);
  } catch (error) {
    tell(bufferError(error, "Couldn’t cross-post. You can retry from your post."));
  }
}
