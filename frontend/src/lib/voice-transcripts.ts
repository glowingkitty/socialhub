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
