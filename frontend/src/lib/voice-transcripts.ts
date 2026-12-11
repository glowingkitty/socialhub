/**
 * A voice message's transcript (docs/specs/voice-transcription.md): the one the sender's app made
 * and sent encrypted with the audio, else the one this account's app made on a device as the
 * fallback (an encrypted owner record, `backend().chats.voiceTranscripts`). Without either, a
 * reader can ask for a rough one made in this browser (Whistle, lazily loaded; "Web" in the spec),
 * saved the same way and marked `rough` until a native app replaces it.
 */
import { useEffect, useSyncExternalStore } from "react";
import { backend } from "./backend";
import { chatMediaBlob } from "./chat-media";
import type { TranscriptWord } from "./whistle/engine";
import type { ChatMedia, Conversation, Message, VoiceTranscript } from "./types";

const REFRESH_MS = 30_000;
const saved = new Map<string, { at: number; map: Record<string, VoiceTranscript> }>();
const loading = new Set<string>();
const listeners = new Set<() => void>();
let version = 0;
const subscribe = (l: () => void) => { listeners.add(l); return () => listeners.delete(l); };
const snapshot = () => version;

async function load(chatId: string) {
  const fetcher = backend().chats?.voiceTranscripts;
  if (!fetcher || loading.has(chatId)) return;
  const known = saved.get(chatId);
  if (known && Date.now() - known.at < REFRESH_MS) return;
  loading.add(chatId);
  try {
    // Rough ones made here but not saved stay (the account may have none of its own).
    saved.set(chatId, { at: Date.now(), map: { ...saved.get(chatId)?.map, ...await fetcher(chatId) } });
    changed();
  } catch {
    // Offline or signed out: try again next time a voice message without one is shown.
  } finally {
    loading.delete(chatId);
  }
}

/** A rough transcript being made here: model download share (until 1), then "working"; or failed. */
export type RoughState = { phase: "loading"; share: number } | { phase: "working" } | { phase: "failed"; error: string };
const rough = new Map<string, RoughState>();
const timings = new Map<string, { text: string; words: TranscriptWord[] }>();
const roughKey = (chatId: string, messageId: string, index: number) => `${chatId}/${messageId}/${index}`;
function changed() { version++; for (const l of listeners) l(); }
/** Made here but not saved (demo, guests, offline): kept for this page. */
function keep(chatId: string, key: string, transcript: VoiceTranscript) {
  const entry = saved.get(chatId) ?? { at: 0, map: {} };
  entry.map[key] = transcript;
  saved.set(chatId, entry);
}

export function useRoughState(chatId: string, messageId: string, index: number): RoughState | null {
  useSyncExternalStore(subscribe, snapshot, snapshot);
  return rough.get(roughKey(chatId, messageId, index)) ?? null;
}

/**
 * Makes a rough transcript of voice message `index` in this browser and saves it for the account
 * (end-to-end encrypted, `rough`). One at a time per message; the text replaces the button.
 */
export async function transcribeHere(chat: Conversation, message: Message, index: number) {
  const id = roughKey(chat.id, message.id, index);
  const state = rough.get(id);
  if (state && state.phase !== "failed") return;
  rough.set(id, { phase: "loading", share: 0 });
  changed();
  try {
    const [{ roughTranscript }, audio] = await Promise.all([import("./whistle/engine"), chatMediaBlob(chat, message, index)]);
    const result = await roughTranscript(audio, navigator.language, (share) => {
      rough.set(id, share >= 1 ? { phase: "working" } : { phase: "loading", share });
      changed();
    });
    if (!result.text.trim()) throw new Error("transcriber_empty");
    const transcript: VoiceTranscript = { text: result.text.trim(), ...(result.language ? { lang: result.language } : {}), rough: true };
    const key = `${message.id}/${index}`;
    keep(chat.id, key, transcript);
    if (result.words?.length) timings.set(id, { text: transcript.text, words: result.words });
    rough.delete(id);
    changed();
    await backend().chats?.saveVoiceTranscript?.(chat.id, message.id, index, transcript).catch(() => {});
  } catch (error) {
    rough.set(id, { phase: "failed", error: (error as Error)?.message ?? "transcriber_failed" });
    changed();
  }
}

const aligning = new Set<string>();

/** Recover timings for an existing transcript from audio already opened for playback. */
export async function prepareVoiceTiming(chat: Conversation, message: Message, index: number, transcript: VoiceTranscript) {
  const id = roughKey(chat.id, message.id, index);
  if (timings.has(id) || aligning.has(id) || rough.has(id)) return;
  aligning.add(id);
  try {
    const { modelCached, roughTranscript } = await import("./whistle/engine");
    if (!await modelCached()) return;
    const audio = await chatMediaBlob(chat, message, index);
    const result = await roughTranscript(audio, transcript.lang);
    if (result.text.trim() === transcript.text.trim() && result.words?.length) {
      timings.set(id, { text: transcript.text, words: result.words });
      changed();
    }
  } catch {
    // The existing transcript stays available when local alignment fails.
  } finally {
    aligning.delete(id);
  }
}

export function useVoiceTimings(chatId: string, messageId: string, index: number, transcript: VoiceTranscript | null) {
  useSyncExternalStore(subscribe, snapshot, snapshot);
  const local = timings.get(roughKey(chatId, messageId, index));
  return local && local.text === transcript?.text ? local.words : undefined;
}

export function useVoiceTranscript(chat: Conversation, message: Message, index: number, item: ChatMedia): VoiceTranscript | null {
  useSyncExternalStore(subscribe, snapshot, snapshot);
  const missing = !item.transcript?.text;
  useEffect(() => { if (missing) void load(chat.id); }, [chat.id, missing, message.id]);
  return item.transcript?.text ? item.transcript : saved.get(chat.id)?.map[`${message.id}/${index}`] ?? null;
}

/** This account's saved fallback transcript of voice message `index`, if already loaded. */
export function savedVoiceTranscript(chatId: string, messageId: string, index: number): VoiceTranscript | null {
  return saved.get(chatId)?.map[`${messageId}/${index}`] ?? null;
}

/**
 * The chat list row (docs/specs/voice-transcription.md "Previews"): the transcript text for the
 * last message's voice message when it has none of its own, loading this account's saved
 * fallbacks for that chat once; null until one exists (the row then says "Voice message · 0:07"
 * and updates by itself).
 */
export function useListVoiceTranscript(chatId: string, message: Message | undefined): string | null {
  useSyncExternalStore(subscribe, snapshot, snapshot);
  const index = message && !message.text ? message.media?.findIndex((m) => m.kind === "audio") ?? -1 : -1;
  const missing = index >= 0 && !message?.media?.[index]?.transcript?.text;
  useEffect(() => { if (missing) void load(chatId); }, [chatId, missing, message?.id]);
  return missing && message ? savedVoiceTranscript(chatId, message.id, index)?.text ?? null : null;
}
