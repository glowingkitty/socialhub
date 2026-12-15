/** Voice transcripts are generated on-device and synced as encrypted chat companions. */
import { useEffect, useSyncExternalStore } from "react";
import { backend } from "./backend";
import { chatMediaBlob } from "./chat-media";
import { chatKnown, currentNetwork, effectiveSettings } from "./media-sync";
import { communityMediaProtected } from "./components/ChatPhotoProtection";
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

/** A rough transcript being made here: working (including model loading) or failed. */
export type RoughState = { phase: "working" } | { phase: "failed"; error: string };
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
export async function transcribeHere(chat: Conversation, message: Message, index: number, source?: Blob | string) {
  const id = roughKey(chat.id, message.id, index);
  const state = rough.get(id);
  if (message.media?.[index]?.transcript?.text || savedVoiceTranscript(chat.id, message.id, index)?.text || state?.phase === "working") return;
  rough.set(id, { phase: "working" });
  changed();
  try {
    const readAudio = source instanceof Blob ? Promise.resolve(source)
      : source ? fetch(source).then((response) => response.blob()) : chatMediaBlob(chat, message, index);
    const [{ roughTranscript }, audio] = await Promise.all([import("./whistle/engine"), readAudio]);
    const result = await roughTranscript(audio, navigator.language);
    if (!result.text.trim()) throw new Error("transcriber_empty");
    const transcript: VoiceTranscript = { text: result.text.trim(), ...(result.language ? { lang: result.language } : {}), rough: true };
    const key = `${message.id}/${index}`;
    const save = backend().chats?.saveVoiceTranscript;
    if (save) await save(chat.id, message.id, index, transcript);
    else keep(chat.id, key, transcript);
    if (result.words?.length) timings.set(id, { text: transcript.text, words: result.words });
    rough.delete(id);
    changed();

  } catch (error) {
    rough.set(id, { phase: "failed", error: (error as Error)?.message ?? "transcriber_failed" });
    changed();
  }
}

/** When the foreground session syncs a chat, start eligible newly arrived voice messages
 * even if its conversation isn’t currently open. Opening a chat remains a retry path. */
export async function transcribeIncoming(chat: Conversation, messages: Message[]) {
  const sync = backend().chats?.mediaSync;
  const network = currentNetwork();
  if (!sync || network === "offline" || !chatKnown(chat)) return;
  for (const message of messages) {
    if (message.authorId === "me" || message.expiry || communityMediaProtected(chat, message)) continue;
    for (const [index, item] of (message.media ?? []).entries()) {
      if (item.kind !== "audio" || item.transcript?.text || rough.has(roughKey(chat.id, message.id, index))) continue;
      const decision = await sync.policy({ kind: "audio", size: item.size ?? 0, network, settings: effectiveSettings(), known: true }).catch(() => null);
      const current = chat.messages.find((entry) => entry.id === message.id);
      if (decision?.policy === "auto" && current && !current.deleted && !current.expiry) {
        await transcribeHere(chat, current, index);
      }
    }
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
