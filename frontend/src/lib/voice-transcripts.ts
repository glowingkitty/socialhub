/**
 * A voice message's transcript (docs/specs/voice-transcription.md): the one the sender's app made
 * and sent encrypted with the audio, else the one this account's app made on a device as the
 * fallback (an encrypted owner record, `backend().chats.voiceTranscripts`). The web never
 * transcribes; without either it says "Open the app to transcribe".
 */
import { useEffect, useSyncExternalStore } from "react";
import { backend } from "./backend";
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
    saved.set(chatId, { at: Date.now(), map: await fetcher(chatId) });
    version++;
    for (const l of listeners) l();
  } catch {
    // Offline or signed out: try again next time a voice message without one is shown.
  } finally {
    loading.delete(chatId);
  }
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
