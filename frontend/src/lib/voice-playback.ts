/**
 * Which voice message is playing (docs/specs/chat-files.md "Playback"; Marco, 5 Dec 2026, like
 * Telegram): one at a time, and when one ends the next message plays by itself if it is a voice
 * message from the same sender. A message from someone else, any other message or the end of the
 * chat stops it. Apple: `VoicePlayback` in SocialHubKit (same rule).
 */
import { useSyncExternalStore } from "react";
import type { Conversation, Message } from "./types";

export interface VoiceSlot { chatId: string; messageId: string; index: number }
interface State {
  /** The voice message playing now (or asked to start by the previous one ending). */
  current: VoiceSlot | null;
  /** Set when `current` was started by the previous message ending, not by a tap. */
  auto: boolean;
}
let speechSequence: { slot: VoiceSlot; finish(completed: boolean): void } | undefined;
let state: State = { current: null, auto: false };
const listeners = new Set<() => void>();
const set = (next: State) => { state = next; for (const l of listeners) l(); };
const subscribe = (l: () => void) => { listeners.add(l); return () => listeners.delete(l); };
const get = () => state;

export const sameSlot = (a: VoiceSlot | null, b: VoiceSlot) =>
  !!a && a.chatId === b.chatId && a.messageId === b.messageId && a.index === b.index;

export function useVoicePlayback() {
  return useSyncExternalStore(subscribe, get, get);
}
/** This voice message started (a tap): every other one pauses. */
export function playing(slot: VoiceSlot) {
  if (!sameSlot(state.current, slot) || state.auto) set({ current: slot, auto: false });
}
/** It was paused by hand: nothing follows. */
export function paused(slot: VoiceSlot) {
  if (sameSlot(state.current, slot)) set({ current: null, auto: false });
  if (speechSequence && sameSlot(speechSequence.slot, slot)) speechSequence.finish(false);
}

/** The voice message after `slot`, if the next message is one from the same sender. */
export function nextVoice(chat: Conversation, slot: VoiceSlot): VoiceSlot | null {
  const messages = chat.messages;
  const at = messages.findIndex((m) => m.id === slot.messageId);
  if (at < 0) return null;
  const voices = (m: Message) => (m.media ?? []).map((item, index) => ({ item, index })).filter(({ item }) => item.kind === "audio");
  // A second voice message in the same message comes first.
  const later = voices(messages[at]).find(({ index }) => index > slot.index);
  if (later) return { chatId: slot.chatId, messageId: slot.messageId, index: later.index };
  const author = messages[at].authorId;
  const next = messages[at + 1];
  if (!next || next.authorId !== author || next.system || next.call || next.deleted
      || (next.expiry && next.expiry.status !== "opened")) return null;
  const first = voices(next)[0];
  return first ? { chatId: slot.chatId, messageId: next.id, index: first.index } : null;
}

/** It played to the end: the next voice message from the same sender starts by itself. */
export function ended(chat: Conversation, slot: VoiceSlot) {
  if (!sameSlot(state.current, slot)) return;
  if (speechSequence && sameSlot(speechSequence.slot, slot)) {
    const { finish } = speechSequence;
    set({ current: null, auto: false });
    finish(true);
    return;
  }
  const next = nextVoice(chat, slot);
  set(next ? { current: next, auto: true } : { current: null, auto: false });
}

export function stopVoicePlayback() {
  if (state.current) paused(state.current);
}


/** Read-aloud uses the existing voice player for audio attachments in the sequence. */
export function playVoiceInSpeech(slot: VoiceSlot, signal: AbortSignal) {
  if (signal.aborted) return Promise.resolve(false);
  return new Promise<boolean>((resolve) => {
    const abort = () => paused(slot);
    speechSequence = {
      slot,
      finish(completed) {
        speechSequence = undefined;
        signal.removeEventListener("abort", abort);
        resolve(completed);
      },
    };
    signal.addEventListener("abort", abort, { once: true });
    set({ current: slot, auto: true });
  });
}
