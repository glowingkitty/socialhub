// On-device summaries per message part (Marco, 14 Dec 2026; SocialHubKit `MessageSummaries` on Apple).
// Automatic for long voice messages (and calls on the device that transcribed them); for any text
// message, voice message, call card or PDF on request ("Summarize" in the message menu). Made by the
// browser's on-device model, then shared end-to-end encrypted with everyone in the chat (core
// `message_summary_record`), so all their devices show it. Until it is shared (offline) it is kept
// sealed in this browser (media-store) and sent later. The server only ever sees ciphertext.
import { privatePrefs } from "./secure-store";
import { knownNames } from "./known-names";
import { createContext, useContext, useSyncExternalStore } from "react";
import { acceptSummary, isSummaryEligible, type SummaryKind } from "./message-summary";
import { getSealedNote, putSealedNote } from "./media-store";
import type { Message, MessageSummaryRecord } from "./types";
import { SummaryQueue } from "./summary-queue";
import { events, record } from "./diagnostics/log";
import { backend } from "./backend";

export type SummaryPhase = "reading" | "loading" | "generating";
export type SummaryFailure = "short" | "unavailable" | "load" | "context" | "empty" | "rejected" | "source" | "runtime";
const failureCodes: Record<SummaryFailure, number> = {
  short: 40, unavailable: 41, load: 42, context: 44, empty: 46, rejected: 47, source: 48, runtime: 50,
};

class SummaryError extends Error {
  constructor(readonly reason: SummaryFailure) { super(reason); }
}

export type SummaryState =
  | { status: "idle" }
  | { status: "working"; phase: SummaryPhase; progress: number | null }
  | { status: "done"; text: string }
  | { status: "failed"; reason: SummaryFailure };

/** `chat/message/part`: part is `text`, `voice-<index>`, `pdf-<index>` or `call`. */
export const summaryKey = (chat: string, message: string, part: string) => `${chat}/${message}/${part}`;

const IDLE: SummaryState = { status: "idle" };
const states = new Map<string, SummaryState>();
const requests = new Map<string, number>();
const cancelledKey = "socialhub-summaries-cancelled";
const cancelled = (): string[] => {
  try { return JSON.parse(privatePrefs.get(cancelledKey) ?? "[]") as string[]; } catch { return []; }
};
const queue = new SummaryQueue(cancelled(), (keys) => {
  try { privatePrefs.set(cancelledKey, JSON.stringify(keys)); } catch { /* memory-only */ }
});
/** The job now wanted for a part (queued or running); a late answer of an older one is dropped. */
const wanted = new Map<string, symbol>();
/** The chat on screen: its messages are summarised first. */
export function focusSummaries(chat: string | undefined) { queue.openChat = chat; }
const listeners = new Set<() => void>();
const emit = () => { for (const listener of listeners) listener(); };
function set(key: string, state: SummaryState) {
  states.set(key, state);
  emit();
}
const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
};

export function useSummary(key: string | undefined): SummaryState {
  return useSyncExternalStore(subscribe, () => (key && states.get(key)) || IDLE);
}
/** Counts "Summarize" taps for a part: the component holding its text starts the work. */
export function useSummaryRequest(key: string | undefined): number {
  return useSyncExternalStore(subscribe, () => (key && requests.get(key)) || 0);
}
export function requestSummary(key: string) {
  requests.set(key, (requests.get(key) ?? 0) + 1);
  emit();
}
const before = new Map<string, SummaryState>();
/**
 * Stops at once: the earlier summary (if any) shows again; a late answer from the model is dropped.
 * The message is remembered and not summarised automatically again.
 */
export function cancelSummary(key: string) {
  queue.cancel(key);
  if (wanted.delete(key)) set(key, before.get(key) ?? IDLE);
}

// The browser's on-device model (Chrome's Summarizer). Checked once; the menu offers Summarize only with it.
type Options = {
  type: "tldr"; format: "plain-text"; length: "short" | "medium"; sharedContext?: string;
  expectedInputLanguages?: string[]; outputLanguage?: string;
};
interface Session { summarize(text: string, options: { signal: AbortSignal }): Promise<string>; destroy(): void; inputQuota?: number }
type API = { availability(options: Options): Promise<string>; create(options: Options & { signal: AbortSignal }): Promise<Session> };
const api = () => (globalThis as typeof globalThis & { Summarizer?: API }).Summarizer;
const BASE: Options = { type: "tldr", format: "plain-text", length: "short" };

const summaryPreference = "socialhub-summary-browser-enabled";
const preference = () => {
  try { return localStorage.getItem(summaryPreference) !== "off"; } catch { return true; }
};
let browserEnabled = preference();
export function setBrowserSummaryEnabled(enabled: boolean) {
  browserEnabled = enabled;
  try { localStorage.setItem(summaryPreference, enabled ? "on" : "off"); } catch { /* memory-only preference */ }
  if (!enabled) for (const key of queue.keys()) {
    queue.drop(key);
    if (wanted.delete(key)) set(key, before.get(key) ?? IDLE);
  }
  emit();
}
export function useBrowserSummaryEnabled() {
  return useSyncExternalStore(subscribe, () => browserEnabled);
}

/** Settings "Show AI summaries": off hides summaries, one's own and the chat's; the full text,
 * transcript included, stays. One asked for on purpose is still shown. */
const showPreference = "socialhub-show-summaries";
const shownPreference = () => {
  try { return localStorage.getItem(showPreference) !== "off"; } catch { return true; }
};
let shown = shownPreference();
export function setSummariesShown(value: boolean) {
  shown = value;
  try { localStorage.setItem(showPreference, value ? "on" : "off"); } catch { /* memory-only preference */ }
  emit();
}
export function useSummariesShown() {
  return useSyncExternalStore(subscribe, () => shown);
}

let available: boolean | undefined;
let checking: Promise<boolean> | undefined;
export function summaryModelAvailable(): Promise<boolean> {
  checking ??= (async () => {
    try { available = !!api() && await api()!.availability(BASE) === "available"; } catch { available = false; }
    emit();
    return available;
  })();
  return checking;
}
export function useSummaryModel(): boolean {
  void summaryModelAvailable();
  return useSyncExternalStore(subscribe, () => browserEnabled && available === true);
}

// i18n-ignore: model context, never displayed
const CONTEXT: Record<SummaryKind, string> = {
  voice: "A chat message. Write the shorter version its sender could have sent: first person, as the sender, same language and tone. Never write about the sender in the third person. Keep doubt such as \"I think\" or \"probably\"; do not turn a casual message into decisions or tasks. After a correction keep only the corrected value. A few plain sentences, no bullet points.",
  call: "A call transcript; each line starts with the speaker's name. One summary for everyone who was in it: what was talked about and, if anything, what was decided or who does what and when, naming participants where it matters. Keep doubt as doubt. Use the source language. A short plain paragraph, no bullet points.",
  document: "A document shared in a chat. Say what it is and its most important content for the reader, in a short plain paragraph, no bullet points.",
};

// Space and event names of this device (never contact names: summaries are shared with the chat).
const spelling = () => {
  const { spaces, events } = knownNames();
  const names = [...spaces, ...events].slice(0, 40);
  return names.length ? ` If one of these names comes up, spell it like this: ${names.join(", ")}.` : ""; // i18n-ignore: model context
};

/** Pieces of about `size` characters, cut at whitespace when possible. */
export function summaryChunks(text: string, size = 3_000): string[] {
  const pieces: string[] = [];
  let rest = text.trim();
  while (rest.length > size) {
    let at = size;
    while (at > size / 2 && !/\s/u.test(rest[at])) at--;
    if (at <= size / 2) at = size;
    // Keep an astral character together if a long word must be split.
    if (/^[\uDC00-\uDFFF]$/u.test(rest[at])) at--;
    pieces.push(rest.slice(0, at).trim());
    rest = rest.slice(at).trim();
  }
  if (rest) pieces.push(rest);
  return pieces;
}

async function makeSummary(text: string, kind: SummaryKind, lang: string | undefined, signal: AbortSignal,
  onProgress: (phase: SummaryPhase, done: number | null) => void): Promise<string> {
  const model = api();
  if (!isSummaryEligible(text)) throw new SummaryError("short");
  if (!browserEnabled || !model) throw new SummaryError("unavailable");
  const language = lang?.split("-")[0].toLowerCase();
  const options: Options = {
    ...BASE, sharedContext: CONTEXT[kind] + spelling(), length: "short",
    ...(language ? { expectedInputLanguages: [language], outputLanguage: language } : {}),
  };
  if (await model.availability(options) !== "available") throw new SummaryError("unavailable");
  signal.throwIfAborted();
  const session = await model.create({ ...options, signal });
  try {
    signal.throwIfAborted();
    onProgress("generating", null);
    let source = text;
    for (let round = 0; ; round++) {
      const pieces = summaryChunks(source);
      if (pieces.length <= 1) break;
      const notes: string[] = [];
      for (const [index, piece] of pieces.entries()) {
        signal.throwIfAborted();
        const note = (await session.summarize(piece, { signal })).trim();
        if (!note) throw new SummaryError("empty");
        notes.push(note);
        onProgress("generating", 1 - 2 ** -round + (index + 1) / pieces.length * 2 ** -(round + 1));
      }
      const merged = notes.join("\n");
      if (merged.length >= source.length * 0.9) throw new SummaryError("context");
      source = merged;
    }
    let failure: SummaryFailure = "empty";
    for (let attempt = 0; attempt < 2; attempt++) {
      signal.throwIfAborted();
      const output = await session.summarize(source, { signal });
      const accepted = acceptSummary(output, text);
      if (accepted) return accepted;
      if (output.trim()) failure = "rejected";
    }
    throw new SummaryError(failure);
  } finally {
    session.destroy();
  }
}

const digest = async (text: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text))),
  (byte) => byte.toString(16).padStart(2, "0")).join("");
const noteId = (key: string) => `${key}/summary-v1`;

/** Shares a summary made here with everyone in the chat (null in the demo, which has no server). */
export type Share = ((text: string, again: boolean) => Promise<void>) | null;
type Note = { text: string; shared: boolean; again?: boolean };
const readNote = async (key: string, bound: string): Promise<Note | undefined> => {
  const raw = await getSealedNote(noteId(key), bound).catch(() => undefined);
  if (!raw) return;
  try { return JSON.parse(raw) as Note; } catch { return { text: raw, shared: false }; }
};

/**
 * A summary made earlier in this browser for exactly this source (`context`: the text itself, hashed,
 * or for a file that never changes a fixed `{ id }`). One that could not be shared yet (offline) shows
 * here and is shared now; a shared one shows from the chat instead.
 */
export async function loadSummary(key: string, context: string | { id: string }, share: Share = null, sharedExists = false) {
  if (wanted.has(key) || publishing.has(key)) return;
  const bound = typeof context === "string" ? await digest(context) : context.id;
  const note = await readNote(key, bound);
  if (!note || note.shared || (sharedExists && !note.again) || wanted.has(key) || publishing.has(key)) return;
  set(key, { status: "done", text: note.text });
  if (share) await publish(key, bound, note, share);
}

const publishing = new Set<string>();
async function publish(key: string, bound: string, note: Note, share: NonNullable<Share>) {
  if (publishing.has(key)) return;
  publishing.add(key);
  try {
    await share(note.text, note.again ?? false);
    const current = states.get(key);
    if (current?.status !== "done" || current.text !== note.text) return;
    await putSealedNote(noteId(key), bound, JSON.stringify({ ...note, shared: true } satisfies Note));
    if (states.get(key) === current) set(key, IDLE);
  } catch {
    // Offline: it stays here, marked unshared, and goes out the next time this message shows.
  } finally {
    publishing.delete(key);
  }
}

/**
 * Queues a summary of a part (made, then shared with the chat). `manual` (the default): the reader asked
 * for it, so it goes first and lifts an earlier cancel; an automatic one never restarts a cancelled one.
 * `source` gives the text, which may take a while (a PDF's pages) and reports its share of the progress.
 * `stillWanted`: checked again before sharing, so a device does not resend when another one's
 * automatic summary arrived meanwhile.
 */
export function runSummary(key: string, kind: SummaryKind, lang: string | undefined,
  source: (signal: AbortSignal, progress: (done: number) => void) => Promise<string>,
  options: { context?: { id: string }; share?: Share; again?: boolean; stillWanted?: () => boolean; manual?: boolean; sentAt?: number } = {}) {
  const manual = options.manual ?? true;
  if (!manual && (queue.has(key) || queue.wasCancelled(key))) return;
  const token = Symbol();
  const previous = states.get(key);
  if (previous?.status !== "working") before.set(key, previous?.status === "done" ? previous : IDLE);
  const first = (kind === "document" ? "reading" : "loading") as SummaryPhase;
  wanted.set(key, token);
  // A requested one shows at once that it is coming; an automatic one only when its turn comes.
  if (manual) set(key, { status: "working", phase: first, progress: null });
  queue.submit({ key, chat: key.split("/")[0], sentAt: options.sentAt ?? 0, manual }, async (signal) => {
    const current = () => wanted.get(key) === token && !signal.aborted;
    if (!current()) return;
    let phase = first;
    set(key, { status: "working", phase, progress: null });
    try {
      const progress = (next: SummaryPhase, value: number | null) => {
        signal.throwIfAborted();
        phase = next;
        set(key, { status: "working", phase, progress: value });
      };
      const text = await source(signal, (done) => {
        if (kind === "document") progress("reading", done);
      });
      progress("loading", null);
      const summary = await makeSummary(text, kind, lang, signal, progress);
      if (!current()) return;
      if (options.stillWanted && !options.stillWanted()) { wanted.delete(key); set(key, IDLE); return; }
      const bound = options.context?.id ?? await digest(text);
      if (!current()) return;
      wanted.delete(key);
      set(key, { status: "done", text: summary });
      const note: Note = { text: summary, shared: false, again: options.again };
      await putSealedNote(noteId(key), bound, JSON.stringify(note)).catch(() => undefined);
      if (options.share) await publish(key, bound, note, options.share);
    } catch (error) {
      if (!current()) return;
      wanted.delete(key);
      const reason = error instanceof SummaryError ? error.reason
        : phase === "reading" ? "source" : phase === "loading" ? "load"
        : error instanceof DOMException && error.name === "QuotaExceededError" ? "context" : "runtime";
      record(events.console, failureCodes[reason]);
      set(key, { status: "failed", reason });
    } finally {
      // Stopped to wait its turn again (a requested one goes first).
      if (signal.aborted && wanted.get(key) === token) set(key, before.get(key) ?? IDLE);
    }
  });
}

/** The part "Summarize" works on: the voice message, else the PDF, else the text. */
export function messageSummaryPart(chatId: string, message: Message): string | undefined {
  if (message.deleted || message.expiry || message.sticker || message.callTranscript || message.callSummary) return;
  const media = message.media ?? [];
  const voice = media.findIndex((item) => item.kind === "audio");
  if (voice >= 0) return summaryKey(chatId, message.id, `voice-${voice}`);
  const pdf = media.findIndex((item) => item.kind === "file" && (item.mime === "application/pdf" || /\.pdf$/iu.test(item.filename ?? "")));
  if (pdf >= 0) return summaryKey(chatId, message.id, `pdf-${pdf}`);
  return isSummaryEligible(message.text) ? summaryKey(chatId, message.id, "text") : undefined;
}

/**
 * How a summary made here reaches the chat: `target` and `part` for a message, or `{ call }` for a call.
 * `again`: "Summarize again" (replaces the shown one for everyone). Null without a server (the demo).
 */
export function shareTo(chatId: string, to: { target: string; part: string } | { call: string }): Share {
  const share = backend().chats?.shareSummary;
  if (!share) return null;
  return (text, again) => share(chatId, { ...to, text, model: "browser", again });
}

/** The part (`text`, `voice-0`, `pdf-0`) of a summary key. */
export const summaryPartOf = (key: string) => key.slice(key.lastIndexOf("/") + 1);

/** The open chat's shared summaries by `messageId/part` (message-summary.ts `sharedSummaries`). */
export const SharedSummaries = createContext<ReadonlyMap<string, MessageSummaryRecord>>(new Map());
export function useSharedSummary(messageId: string, part: string): MessageSummaryRecord | undefined {
  return useContext(SharedSummaries).get(`${messageId}/${part}`);
}
