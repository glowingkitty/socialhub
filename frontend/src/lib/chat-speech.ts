/** A chat-wide queue shared by the message timeline and the mini-player. */
import { useSyncExternalStore } from "react";
import { calls } from "#lib/calls/state";
import { language } from "#lib/i18n";
import { subscribeStore } from "#lib/store";
import type { Conversation, Message } from "#lib/types";
import { onVoiceStart, pauseHeld, playReadAloudVoice, resumeHeld, stopVoicePlayback } from "#lib/voice-playback";

type Clip = { message: Message } & ({ text: string } | { audio: number });
interface Playback {
  owner: string;
  chatId: string;
  message: Message;
  offset: number;
  paused: boolean;
  text: string;
  audio?: number;
  previous: boolean;
  next: boolean;
}

export const speechOwner = (chatId: string | undefined, messageId: string) => `${chatId ?? ""}/${messageId}`;

function clipsFor(message: Message): Clip[] {
  if (message.deleted || message.system || message.call || message.callTranscript || message.callSummary
    || message.messageSummary || message.place || message.sticker || (message.upload && message.upload.phase !== "sent")
    || (message.expiry && message.expiry.status !== "opened")
    || (message.expiresAt && Date.parse(message.expiresAt) <= Date.now())) return [];
  const audio = (message.media ?? []).flatMap((item, index) =>
    item.kind === "audio" ? [{ message, audio: index }] : []);
  return audio.length ? audio : message.text.trim() ? [{ message, text: message.text }] : [];
}

export function canSpeakMessage(message: Message) {
  const first = clipsFor(message)[0];
  return first && "text" in first;
}

interface Queue {
  chat: Conversation;
  clips: Clip[];
  index: number;
  cursor: string;
  through?: Pick<Message, "id" | "sequence">;
  following?: (id: string) => Promise<Message[]>;
  unavailable: () => void;
  voices: Map<string, SpeechSynthesisVoice>;
  utterance?: SpeechSynthesisUtterance;
  paused: boolean;
  callPaused: boolean;
  waiting: boolean;
  pending?: number;
}

let queue: Queue | undefined;
let playback: Playback | undefined;
const listeners = new Set<() => void>();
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

export function useSpeakingMessage(chatId: string | undefined) {
  return useSyncExternalStore(subscribe,
    () => playback?.chatId === chatId ? playback?.message.id : undefined, () => undefined);
}

export function useChatSpeech(owner: string) {
  return useSyncExternalStore(subscribe,
    () => playback?.owner === owner && playback.audio === undefined ? playback : undefined, () => undefined);
}

export function stopChatSpeech() {
  const current = queue;
  if (!current) return;
  queue = undefined;
  update();
  if (current.utterance) window.speechSynthesis.cancel();
  if (current.clips[current.index] && "audio" in current.clips[current.index]) stopVoicePlayback();
}
onVoiceStart(stopChatSpeech);

function duringCall() {
  return !!calls.current && calls.current.phase !== "ended";
}

export function pauseChatSpeech() {
  if (!queue) return;
  queue.callPaused = false;
  pause(queue);
}

function pause(current: Queue) {
  if (current.paused) return;
  current.paused = true;
  if (current.utterance) window.speechSynthesis.pause();
  else pauseHeld();
  if (playback) update({ ...playback, paused: true });
}

export function resumeChatSpeech() {
  if (!queue?.paused || duringCall()) return;
  queue.paused = false;
  queue.callPaused = false;
  if (playback) update({ ...playback, paused: false });
  if (queue.pending !== undefined) void advance(queue, queue.pending);
  else if (queue.utterance) window.speechSynthesis.resume();
  else resumeHeld();
}

subscribeStore(() => {
  if (!queue) return;
  if (duringCall() && !queue.paused) {
    queue.callPaused = true;
    pause(queue);
  } else if (!duringCall() && queue.callPaused) resumeChatSpeech();
});

function voiceFor(current: Queue, authorId: string, synth: SpeechSynthesis) {
  const local = synth.getVoices().filter((voice) => voice.localService);
  const locale = language().toLowerCase();
  const baseLanguage = locale.split("-")[0];
  const matching = local.filter((voice) => voice.lang.toLowerCase().split("-")[0] === baseLanguage);
  const choices = matching.length ? matching : local;
  const preferred = choices.find((voice) => voice.lang.toLowerCase() === locale && voice.default)
    ?? choices.find((voice) => voice.lang.toLowerCase() === locale) ?? choices.find((voice) => voice.default) ?? choices[0];
  const assigned = current.voices.get(authorId) ?? [preferred, ...choices].find((candidate) =>
    candidate && !Array.from(current.voices.values()).some((used) => used.voiceURI === candidate.voiceURI)) ?? preferred;
  if (assigned) current.voices.set(authorId, assigned);
  return assigned;
}

function adjacent(current: Queue, forward: boolean) {
  const id = current.clips[current.index]?.message.id;
  if (forward) return current.clips.findIndex((clip, index) => index > current.index && clip.message.id !== id);
  const previous = current.clips.slice(0, current.index).reverse().find((clip) => clip.message.id !== id);
  return previous ? current.clips.findIndex((clip) => clip.message.id === previous.message.id) : -1;
}

export function skipChatSpeech(forward: boolean) {
  if (!queue || duringCall()) return;
  const next = adjacent(queue, forward);
  if (next >= 0) void advance(queue, next);
  else if (forward && queue.following) void advance(queue, queue.clips.length);
}

function append(current: Queue, messages: Message[]) {
  for (const message of messages) {
    if (current.through?.sequence !== undefined && message.sequence !== undefined && message.sequence > current.through.sequence) {
      current.following = undefined;
      break;
    }
    if (current.through === undefined || message.authorId !== "me") current.clips.push(...clipsFor(message));
    current.cursor = message.id;
    if (message.id === current.through?.id) {
      current.following = undefined;
      break;
    }
  }
}

async function advance(current: Queue, index: number) {
  current.pending = index;
  if (current.paused || current.waiting) return;
  const cancel = current.utterance;
  current.utterance = undefined;
  if (cancel) window.speechSynthesis.cancel();
  else if (current.clips[current.index] && "audio" in current.clips[current.index]) stopVoicePlayback();

  try {
    while (index >= current.clips.length && current.following) {
      current.waiting = true;
      const batch = await current.following(current.cursor);
      current.waiting = false;
      if (queue !== current) return;
      if (!batch.length || batch.at(-1)?.id === current.cursor) current.following = undefined;
      else append(current, batch);
      if (current.paused) return;
      if (current.pending !== index) { void advance(current, current.pending!); return; }
    }
    const clip = current.clips[index];
    if (!clip) { stopChatSpeech(); return; }
    current.index = index;
    current.pending = undefined;
    const target = {
      owner: speechOwner(current.chat.id, clip.message.id), chatId: current.chat.id, message: clip.message,
      offset: 0, paused: false, text: "text" in clip ? clip.text : "",
      previous: adjacent(current, false) >= 0, next: adjacent(current, true) >= 0 || !!current.following,
    };
    if ("audio" in clip) {
      update({ ...target, audio: clip.audio });
      playReadAloudVoice({ chatId: current.chat.id, messageId: clip.message.id, index: clip.audio },
        current.chat, clip.message, () => { if (queue === current) void advance(current, index + 1); });
      return;
    }
    const synth = window.speechSynthesis;
    const voice = synth && voiceFor(current, clip.message.authorId, synth);
    if (!voice || typeof SpeechSynthesisUtterance === "undefined") throw new Error("Local voice unavailable");
    const utterance = new SpeechSynthesisUtterance(clip.text);
    utterance.voice = voice;
    utterance.lang = voice.lang;
    const active = () => queue === current && current.utterance === utterance;
    utterance.onboundary = ({ charIndex }) => {
      if (active() && playback && charIndex > playback.offset) update({ ...playback, offset: charIndex });
    };
    utterance.onend = () => {
      if (!active()) return;
      current.utterance = undefined;
      if (playback) update({ ...playback, offset: clip.text.length });
      // Keep the last word mounted until its fade is complete.
      window.setTimeout(() => {
        if (queue === current && current.index === index && !current.utterance && current.pending === undefined) {
          void advance(current, index + 1);
        }
      }, 140);
    };
    utterance.onerror = () => { if (active()) fail(current); };
    current.utterance = utterance;
    update(target);
    synth.resume();
    synth.speak(utterance);
  } catch {
    fail(current);
  }
}

function fail(current: Queue) {
  if (queue !== current) return;
  stopChatSpeech();
  current.unavailable();
}

export function speakChatMessages(chat: Conversation, messages: Message[], unavailable: () => void,
  following?: Queue["following"], through?: Queue["through"]) {
  stopChatSpeech();
  stopVoicePlayback();
  const current: Queue = {
    chat, clips: [], index: -1, cursor: "", through, following, unavailable, voices: new Map(),
    paused: false, callPaused: false, waiting: false,
  };
  append(current, messages);
  queue = current;
  if (duringCall()) {
    current.callPaused = true;
    current.paused = true;
  }
  void advance(current, 0);
}
