/**
 * The voice message being recorded, kept at app level (docs/specs/chat-files.md "Recording while
 * you move around"): it starts in a chat, keeps running while you switch tabs or open other
 * chats, and the recording pill (VoiceRecordingPill) shows it on every screen. One recording at a
 * time; starting a call or another recording asks to finish this one first.
 *
 * What was recorded so far is kept in this browser (IndexedDB, `socialhub-voice-drafts`) every
 * second, and the stopped recording until it is sent or deleted, so closing or reloading the page
 * leaves it as a draft in that chat instead of losing it. Drafts never leave the device; sending
 * encrypts them like any voice message. Sign-out and "Delete account" remove them.
 *
 * Apple: `VoiceSession.swift`.
 */
import { useSyncExternalStore } from "react";
import { MAX_VOICE_SECONDS, prepareVoice, startVoice, type PreparedChatFile, type VoiceRecording } from "./chat-files";
import { openPanel } from "./panels";
import { notify } from "./demo";
import { t } from "./i18n";

/** Shown when a recording reaches the length limit and stops by itself. */
export function voiceLimitNote() {
  return t("voice.limitNote", { minutes: MAX_VOICE_SECONDS / 60 });
}

export type VoicePhase = "starting" | "recording" | "paused" | "finishing";
export interface VoiceLive {
  chatId: string;
  /** The chat's or person's name, for the pill ("● 0:42 · Anna"). */
  title: string;
  phase: VoicePhase;
  elapsed: number;
  /** The last few input levels (0…1) for the live bars. */
  levels: number[];
  /** The browser took the microphone away (the recording paused itself). */
  interrupted?: boolean;
  playbackUrl?: string;
}
export interface VoicePreview {
  /** What Send sends: the shortened recording, or the original when chosen or nothing was cut. */
  prepared: PreparedChatFile;
  url: string;
  /** Restored from a draft after the page was closed or reloaded. */
  recovered?: boolean;
  /**
   * Long pauses were shortened on this device (voice-pauses.ts): both versions, so "Send original"
   * can switch back. `useOriginal`: the original is what will be sent.
   */
  pauses?: { original: PreparedChatFile; shortened: PreparedChatFile; from: number; to: number; useOriginal: boolean; urls: [shortened: string, original: string] };
}
export interface VoiceBlock {
  /** What waits: a call, or a recording in another chat. */
  /** Another chat's recording runs (a call never waits for one: `pauseForCall`). */
  reason: "recording";
}
interface VoiceState {
  live: VoiceLive | null;
  /** Chats whose composer is on screen (the pill hides while its own chat's controls show). */
  shown: readonly string[];
  previews: Readonly<Record<string, VoicePreview>>;
  blocked: VoiceBlock | null;
}

let state: VoiceState = { live: null, shown: [], previews: {}, blocked: null };
let recording: VoiceRecording | null = null;
let startRequest: symbol | null = null;
let ticker: ReturnType<typeof setInterval> | null = null;
let lastSave = 0;
const listeners = new Set<() => void>();

function set(change: Partial<VoiceState>) {
  state = { ...state, ...change };
  for (const listener of listeners) listener();
}
const subscribe = (listener: () => void) => { listeners.add(listener); return () => listeners.delete(listener); };
export const voiceState = () => state;
/** The recording and previews, re-rendering only voice UI (not the whole app store). */
export function useVoice() {
  return useSyncExternalStore(subscribe, voiceState, voiceState);
}
/** A recording is running or paused (the pill shows). */
export const recordingNow = () => !!state.live;

// ---- drafts on this device ----

const DB_NAME = "socialhub-voice-drafts";
const STORE = "drafts";
interface StoredVoiceDraft {
  chatId: string;
  title: string;
  mime: string;
  /** Recorded seconds when it was saved (used when the browser can't tell the length). */
  elapsed: number;
  chunks: Blob[];
  /** Stopped (a complete recording waiting to be sent) or cut off mid-recording. */
  complete: boolean;
  savedAt: string;
}
let queue: Promise<unknown> = Promise.resolve();
function transact<T>(mode: IDBTransactionMode, action: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const result = queue.then(async () => {
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open(DB_NAME, 1);
      request.onupgradeneeded = () => request.result.createObjectStore(STORE, { keyPath: "chatId" });
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    try {
      return await new Promise<T>((resolve, reject) => {
        const tx = db.transaction(STORE, mode);
        const request = action(tx.objectStore(STORE));
        tx.oncomplete = () => resolve(request.result);
        tx.onabort = () => reject(request.error ?? tx.error);
      });
    } finally {
      db.close();
    }
  });
  queue = result.catch(() => {});
  return result;
}
const saveDraft = (draft: Omit<StoredVoiceDraft, "savedAt">) =>
  typeof indexedDB === "undefined" ? Promise.resolve() : transact("readwrite", (store) => store.put({ ...draft, savedAt: new Date().toISOString() })).catch(() => {});
const dropDraft = (chatId: string) =>
  typeof indexedDB === "undefined" ? Promise.resolve() : transact("readwrite", (store) => store.delete(chatId)).catch(() => {});
const loadDraft = (chatId: string) =>
  typeof indexedDB === "undefined" ? Promise.resolve(undefined)
    : transact<StoredVoiceDraft | undefined>("readonly", (store) => store.get(chatId)).catch(() => undefined);

function saveLive(force = false) {
  const live = state.live;
  if (!live || !recording) return;
  const now = Date.now();
  if (!force && now - lastSave < 1000) return;
  lastSave = now;
  void saveDraft({ chatId: live.chatId, title: live.title, mime: recording.mime, elapsed: recording.elapsed(), chunks: recording.chunks(), complete: false });
}
if (typeof window !== "undefined") {
  // Closing or hiding the page: keep what was recorded up to now.
  window.addEventListener("pagehide", () => saveLive(true));
  document.addEventListener("visibilitychange", () => { if (document.visibilityState === "hidden") saveLive(true); });
}

// ---- recording ----

function tick() {
  const live = state.live;
  if (!live || !recording || (live.phase !== "recording" && live.phase !== "paused")) return;
  const elapsed = recording.elapsed();
  if (elapsed >= MAX_VOICE_SECONDS) {
    // The soft limit: what was recorded stays as the preview, ready to send.
    void stopRecording().then((preview) => { if (preview) notify(voiceLimitNote()); });
    return;
  }
  if (!recording.paused()) set({ live: { ...live, elapsed, levels: [...live.levels.slice(-39), recording.level()] } });
}

/**
 * Start recording in a chat. Another chat's recording asks to finish first (`blocked`, shown by
 * the pill's dialog) and nothing starts.
 */
export async function startRecording(chatId: string, title: string, stream?: MediaStream | null): Promise<boolean> {
  if (state.live) {
    if (state.live.chatId !== chatId) set({ blocked: { reason: "recording" } });
    return false;
  }
  const request = Symbol();
  startRequest = request;
  pauseWhenStarted = false;
  set({ live: { chatId, title, phase: "starting", elapsed: 0, levels: [] } });
  try {
    const source = await startVoice({
      stream,
      onData: () => { if (startRequest === request) saveLive(); },
      onInterrupted: () => {
        if (startRequest !== request) return;
        void publishPause(true);
      },
    });
    if (startRequest !== request) { source.cancel(); return false; }
    recording = source;
  } catch (error) {
    if (startRequest !== request) return false;
    endLive();
    const text = String((error as Error)?.name ?? "") + String((error as Error)?.message ?? "");
    notify(/NotAllowed|Permission|denied/i.test(text) ? t("voice.micNeeded") : (error as Error).message || t("voice.startFailed"));
    return false;
  }
  // The chat was left and the recording cancelled while the microphone was starting.
  const current = voiceState().live;
  if (current?.chatId !== chatId) { recording.cancel(); recording = null; return false; }
  set({ live: { ...current, phase: "recording" } });
  ticker = setInterval(tick, 100);
  if (pauseWhenStarted) { pauseWhenStarted = false; pauseForCall(); }
  return true;
}

export function pauseRecording() {
  if (!recording || state.live?.phase !== "recording") return;
  recording.pause();
  void publishPause(false);
}
async function publishPause(interrupted: boolean) {
  const source = recording;
  const live = state.live;
  if (!source || !live) return;
  const paused: VoiceLive = { ...live, elapsed: source.elapsed(), phase: "paused", interrupted };
  set({ live: paused });
  const blob = await source.snapshot();
  if (recording !== source || state.live !== paused) return;
  if (blob?.size) set({ live: { ...paused, playbackUrl: URL.createObjectURL(blob) } });
  saveLive(true);
}

export function resumeRecording() {
  if (!recording || state.live?.phase !== "paused") return;
  try {
    recording.resume();
    if (state.live.playbackUrl) URL.revokeObjectURL(state.live.playbackUrl);
    set({ live: { ...state.live, phase: "recording", interrupted: false, playbackUrl: undefined } });
  } catch (error) {
    notify((error as Error).message);
  }
}

function endLive() {
  if (state.live?.playbackUrl) URL.revokeObjectURL(state.live.playbackUrl);
  startRequest = null;
  if (ticker) clearInterval(ticker);
  ticker = null;
  recording = null;
  set({ live: null });
}

/** Stop: the recording becomes that chat's preview (play, delete or send); null if it failed. */
export async function stopRecording(): Promise<VoicePreview | null> {
  const live = state.live;
  const current = recording;
  if (!live || !current || live.phase === "finishing" || live.phase === "starting") return null;
  const chunks = current.chunks();
  set({ live: { ...live, phase: "finishing" } });
  try {
    const prepared = await current.stop();
    if (recording !== current) return null;
    // Long pauses are shortened before the recording is shown or sent (the phase stays "finishing").
    const preview = await withShortenedPauses(prepared);
    if (recording !== current) { releasePreview(preview); return null; }
    endLive();
    setPreview(live.chatId, preview);
    void saveDraft({ chatId: live.chatId, title: live.title, mime: prepared.mime ?? current.mime, elapsed: prepared.duration ?? 0, chunks: [prepared.file], complete: true });
    return preview;
  } catch (error) {
    if (recording !== current) return null;
    endLive();
    // Keep what we have as a draft rather than losing it.
    void saveDraft({ chatId: live.chatId, title: live.title, mime: current.mime, elapsed: live.elapsed, chunks, complete: false });
    notify((error as Error).message || t("voice.prepareFailed"));
    return null;
  }
}

/** Cancel: the recording is discarded (nothing kept). */
export function cancelRecording() {
  const live = state.live;
  if (!live) return;
  if (live.phase !== "finishing") recording?.cancel();
  endLive();
  void dropDraft(live.chatId);
}

/** Longest wait for shortening after Stop (the first one loads a ~3 MB detector); then the original. */
const SHORTEN_WAIT_MS = 15_000;

async function withShortenedPauses(prepared: PreparedChatFile, recovered?: boolean): Promise<VoicePreview> {
  const { shortenVoice } = await import("./voice-pauses");
  const shortened = await Promise.race([shortenVoice(prepared), new Promise<null>((resolve) => setTimeout(resolve, SHORTEN_WAIT_MS, null))]);
  if (!shortened) return { prepared, url: URL.createObjectURL(prepared.file), ...(recovered ? { recovered } : {}) };
  const urls: [string, string] = [URL.createObjectURL(shortened.prepared.file), URL.createObjectURL(prepared.file)];
  return {
    prepared: shortened.prepared, url: urls[0], ...(recovered ? { recovered } : {}),
    pauses: { original: prepared, shortened: shortened.prepared, from: shortened.from, to: shortened.to, useOriginal: false, urls },
  };
}

function releasePreview(preview: VoicePreview) {
  for (const url of preview.pauses?.urls ?? [preview.url]) URL.revokeObjectURL(url);
}

/** "Send original" / "Send shortened": which version of this chat's recording Send sends. */
export function chooseOriginalVoice(chatId: string, useOriginal: boolean) {
  const preview = state.previews[chatId];
  const pauses = preview?.pauses;
  if (!pauses || pauses.useOriginal === useOriginal) return;
  setPreview(chatId, {
    ...preview, prepared: useOriginal ? pauses.original : pauses.shortened, url: pauses.urls[useOriginal ? 1 : 0],
    pauses: { ...pauses, useOriginal },
  });
}

function setPreview(chatId: string, preview: VoicePreview | null) {
  const previews = { ...state.previews };
  const old = previews[chatId];
  if (old && old.pauses && old.pauses.urls !== preview?.pauses?.urls) releasePreview(old);
  else if (old && !old.pauses && old.url !== preview?.url) URL.revokeObjectURL(old.url);
  if (preview) previews[chatId] = preview;
  else delete previews[chatId];
  set({ previews });
}
/**
 * The preview was sent or deleted: forget it and its draft. Resolves once the draft is gone, so a
 * reload right after sending can't bring the sent message back as a draft.
 */
export async function clearPreview(chatId: string): Promise<void> {
  await dropDraft(chatId);
  setPreview(chatId, null);
}

const restoring = new Set<string>();
/**
 * A draft left by a closed or reloaded page becomes this chat's preview again. Browsers whose
 * recordings can't be read back unfinished (some AAC recorders) drop it with a note.
 */
export async function restoreVoiceDraft(chatId: string) {
  if (state.live?.chatId === chatId || state.previews[chatId] || restoring.has(chatId)) return;
  restoring.add(chatId);
  try {
    const draft = await loadDraft(chatId);
    if (!draft?.chunks?.length || state.live?.chatId === chatId || state.previews[chatId]) return;
    try {
      const prepared = await prepareVoice(draft.chunks, draft.mime, draft.elapsed);
      const preview = await withShortenedPauses(prepared, !draft.complete);
      if (state.live?.chatId === chatId || state.previews[chatId]) { releasePreview(preview); return; }
      setPreview(chatId, preview);
    } catch {
      void dropDraft(chatId);
      notify(t("voice.recoverFailed"));
    }
  } finally {
    restoring.delete(chatId);
  }
}

/** Sign-out: drafts belong to the account. */
export async function discardVoiceDrafts() {
  cancelRecording();
  for (const chatId of Object.keys(state.previews)) setPreview(chatId, null);
  if (typeof indexedDB !== "undefined") await transact("readwrite", (store) => store.clear()).catch(() => {});
}

/** A composer for this chat is on screen until the returned function runs. */
export function showingChat(chatId: string) {
  set({ shown: [...state.shown, chatId] });
  return () => {
    const shown = [...state.shown];
    shown.splice(shown.indexOf(chatId), 1);
    set({ shown });
  };
}

export function dismissVoiceBlock() {
  set({ blocked: null });
}
/** Back to the chat that is recording (from the pill or the "finish first" dialog). */
export function openRecordingChat() {
  const live = state.live;
  set({ blocked: null });
  if (live) openPanel({ kind: "chat", id: live.chatId });
}
/**
 * A call comes in, is answered or is started while a voice message is being recorded (owner,
 * 13 Dec 2026): the recording pauses by itself and keeps its draft; nothing blocks the call.
 * After the call the recorder shows the paused draft (Resume, Send, Cancel). A recording still
 * starting pauses as soon as its microphone is ready.
 */
export function pauseForCall() {
  const live = state.live;
  if (!live) return;
  if (live.phase === "starting") { pauseWhenStarted = true; return; }
  if (!recording || live.phase !== "recording") return;
  recording.pause();
  void publishPause(true);
}
let pauseWhenStarted = false;
