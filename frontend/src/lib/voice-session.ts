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

export const VOICE_LIMIT_NOTE = `Voice messages can be up to ${MAX_VOICE_SECONDS / 60} minutes. Yours is ready to send.`;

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
}
export interface VoicePreview {
  prepared: PreparedChatFile;
  url: string;
  /** Restored from a draft after the page was closed or reloaded. */
  recovered?: boolean;
}
export interface VoiceBlock {
  /** What waits: a call, or a recording in another chat. */
  reason: "call" | "recording";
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
    void stopRecording().then((preview) => { if (preview) notify(VOICE_LIMIT_NOTE); });
    return;
  }
  const paused = recording.paused();
  set({ live: { ...live, elapsed, phase: paused ? "paused" : "recording", levels: paused ? live.levels : [...live.levels.slice(-39), recording.level()] } });
}

/**
 * Start recording in a chat. Another chat's recording, or a call, asks to finish first
 * (`blocked`, shown by the pill's dialog) and nothing starts.
 */
export async function startRecording(chatId: string, title: string): Promise<boolean> {
  if (state.live) {
    if (state.live.chatId !== chatId) set({ blocked: { reason: "recording" } });
    return false;
  }
  set({ live: { chatId, title, phase: "starting", elapsed: 0, levels: [] } });
  try {
    recording = await startVoice({
      onData: () => saveLive(),
      onInterrupted: () => {
        if (state.live) set({ live: { ...state.live, phase: "paused", interrupted: true } });
        saveLive(true);
      },
    });
  } catch (error) {
    recording = null;
    set({ live: null });
    const text = String((error as Error)?.name ?? "") + String((error as Error)?.message ?? "");
    notify(/NotAllowed|Permission|denied/i.test(text) ? "Allow the microphone for this site to record a voice message." : (error as Error).message || "Recording didn’t start.");
    return false;
  }
  // The chat was left and the recording cancelled while the microphone was starting.
  const current = voiceState().live;
  if (current?.chatId !== chatId) { recording.cancel(); recording = null; return false; }
  set({ live: { ...current, phase: "recording" } });
  ticker = setInterval(tick, 100);
  return true;
}

export function pauseRecording() {
  if (!recording || state.live?.phase !== "recording") return;
  recording.pause();
  set({ live: { ...state.live, phase: "paused" } });
  saveLive(true);
}
export function resumeRecording() {
  if (!recording || state.live?.phase !== "paused") return;
  try {
    recording.resume();
    set({ live: { ...state.live, phase: "recording", interrupted: false } });
  } catch (error) {
    notify((error as Error).message);
  }
}

function endLive() {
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
    endLive();
    const preview = { prepared, url: URL.createObjectURL(prepared.file) };
    setPreview(live.chatId, preview);
    void saveDraft({ chatId: live.chatId, title: live.title, mime: prepared.mime ?? current.mime, elapsed: prepared.duration ?? 0, chunks: [prepared.file], complete: true });
    return preview;
  } catch (error) {
    endLive();
    // Keep what we have as a draft rather than losing it.
    void saveDraft({ chatId: live.chatId, title: live.title, mime: current.mime, elapsed: live.elapsed, chunks, complete: false });
    notify((error as Error).message || "The recording couldn’t be prepared.");
    return null;
  }
}

/** Cancel: the recording is discarded (nothing kept). */
export function cancelRecording() {
  const live = state.live;
  if (!live) return;
  recording?.cancel();
  endLive();
  void dropDraft(live.chatId);
}

function setPreview(chatId: string, preview: VoicePreview | null) {
  const previews = { ...state.previews };
  const old = previews[chatId];
  if (old && old.url !== preview?.url) URL.revokeObjectURL(old.url);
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
      setPreview(chatId, { prepared, url: URL.createObjectURL(prepared.file), recovered: !draft.complete });
    } catch {
      void dropDraft(chatId);
      notify("A voice message that was being recorded here couldn’t be recovered.");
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
/** Asked before a call starts: false (and the dialog) while a recording runs. */
export function callAllowed() {
  if (!state.live) return true;
  set({ blocked: { reason: "call" } });
  return false;
}
