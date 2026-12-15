/**
 * Read-aloud in the browser (the system's on-device voice). Kept at app level like voice messages
 * (Marco, 15 Dec 2026): the owner is the message (`chatId/messageId`), not the bubble, so leaving
 * the chat keeps it reading and the bubble picks the highlight up again when you come back; the
 * mini-player (`VoiceMiniPlayer`) shows it meanwhile. Apple: `ReadAloudPlayer.swift`.
 */
import { useSyncExternalStore } from "react";
import { language } from "#lib/i18n";
import { onVoiceStart, stopVoicePlayback } from "#lib/voice-playback";

interface Playback {
  owner: string;
  utterance: SpeechSynthesisUtterance;
  offset: number;
  playing: boolean;
  /** Paused from the mini-player. */
  paused?: boolean;
  text: string;
}
/** The owner of one message's read-aloud. */
export const speechOwner = (chatId: string | undefined, messageId: string) => `${chatId ?? ""}/${messageId}`;

let playback: Playback | undefined;
const listeners = new Set<() => void>();
// Some browsers populate the voice list asynchronously after the first query.
if (typeof window !== "undefined") window.speechSynthesis?.getVoices();

function update(next?: Playback) {
  playback = next;
  for (const listener of listeners) listener();
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function useAnyChatSpeech() {
  return useSyncExternalStore(subscribe, () => playback, () => undefined);
}

export function useChatSpeech(owner: string) {
  return useSyncExternalStore(subscribe, () => playback?.owner === owner ? playback : undefined, () => undefined);
}

export function stopChatSpeech(owner?: string) {
  if (!playback || (owner !== undefined && playback.owner !== owner)) return;
  const { playing } = playback;
  update();
  if (playing) window.speechSynthesis.cancel();
}
// A voice message starting stops the reading.
onVoiceStart(() => stopChatSpeech());

export function pauseChatSpeech() {
  if (!playback?.playing || playback.paused) return;
  window.speechSynthesis.pause();
  update({ ...playback, paused: true });
}
export function resumeChatSpeech() {
  if (!playback?.paused) return;
  window.speechSynthesis.resume();
  update({ ...playback, paused: false });
}

export function speakChatText(owner: string, text: string, unavailable: () => void) {
  const synth = window.speechSynthesis;
  if (!synth || typeof SpeechSynthesisUtterance === "undefined") return false;
  const locale = language().toLowerCase();
  const baseLanguage = locale.split("-")[0];
  const local = synth.getVoices().filter((voice) => voice.localService);
  const voice = local.find((item) => item.lang.toLowerCase() === locale)
    ?? local.find((item) => item.lang.toLowerCase().split("-")[0] === baseLanguage)
    ?? local.find((item) => item.default) ?? local[0];
  if (!voice) return false;

  stopChatSpeech();
  stopVoicePlayback();
  const utterance = new SpeechSynthesisUtterance(text);
  utterance.voice = voice;
  utterance.lang = voice.lang;
  utterance.onboundary = ({ charIndex }) => {
    if (playback?.utterance === utterance && charIndex > playback.offset) {
      update({ ...playback, offset: charIndex });
    }
  };
  utterance.onend = () => {
    if (playback?.utterance !== utterance) return;
    update({ ...playback, offset: text.length, playing: false });
    // Leave the last word mounted until its fade is complete.
    window.setTimeout(() => { if (playback?.utterance === utterance) update(); }, 140);
  };
  utterance.onerror = () => {
    if (playback?.utterance !== utterance) return;
    update();
    unavailable();
  };
  update({ owner, utterance, offset: 0, playing: true, text });
  try {
    synth.speak(utterance);
    return true;
  } catch {
    update();
    return false;
  }
}
