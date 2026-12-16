/**
 * The voice message player, kept at app level (docs/specs/chat-files.md "Playback"; Marco,
 * 15 Dec 2026): one audio element for the whole app, owned by this module and not by a chat
 * bubble, so a voice message (and the run of voice messages after it) keeps playing while you
 * switch tabs, open other chats, profiles or settings. Leaving the chat never stops it; the
 * mini-player above the tab bar (`VoiceMiniPlayer`) shows it outside its chat.
 *
 * Rules (Marco, 5 Dec 2026, like Telegram): one at a time, and when one ends the next message plays
 * by itself if it is a voice message from the same sender. A message from someone else, any other
 * message or the end of the chat stops it. Apple: `VoicePlayback` in SocialHubKit (same rule) and
 * `AppVoicePlayer.swift`.
 */
import { useSyncExternalStore } from "react";
import { chatMediaUrl } from "./chat-media";
import { backend } from "./backend";
import { mediaPolicy } from "./media-sync";
import { demo } from "./demo";
import { subscribeStore } from "./store";
import type { Conversation, Message } from "./types";

export interface VoiceSlot { chatId: string; messageId: string; index: number }
interface State {
  /** The voice message playing now (or asked to start by the previous one ending). */
  current: VoiceSlot | null;
  /** Set when `current` was started by the previous message ending, not by a tap. */
  auto: boolean;
  /** The voice message the mini-player holds: playing, or paused from the mini-player. */
  held: VoiceSlot | null;
  /** Waiting for the audio to be decrypted or loaded. */
  loading: boolean;
  duration: number;
  speed: number;
}
let state: State = { current: null, auto: false, held: null, loading: false, duration: 0, speed: 1 };
const listeners = new Set<() => void>();
const set = (next: Partial<State>) => { state = { ...state, ...next }; for (const l of listeners) l(); };
const subscribe = (l: () => void) => { listeners.add(l); return () => { listeners.delete(l); }; };
const get = () => state;

const slotKey = (slot: VoiceSlot) => `${slot.chatId}/${slot.messageId}/${slot.index}`;
export const sameSlot = (a: VoiceSlot | null, b: VoiceSlot) =>
  !!a && a.chatId === b.chatId && a.messageId === b.messageId && a.index === b.index;

export function useVoicePlayback() {
  return useSyncExternalStore(subscribe, get, get);
}

// ---- the time, separately: it changes every frame, and only the playing bubble needs it ---------

/** Where each voice message was left (so pausing one and playing another keeps both places). */
const positions = new Map<string, number>();
const timeListeners = new Set<() => void>();
let clock = 0;
function tickTime() { for (const l of timeListeners) l(); }
const subscribeTime = (l: () => void) => { timeListeners.add(l); return () => { timeListeners.delete(l); }; };
/** The position of this voice message in seconds (live while it plays). */
export function voiceTime(slot: VoiceSlot) {
  if (state.held && sameSlot(state.held, slot) && audio && audio.src) return audio.currentTime;
  return positions.get(slotKey(slot)) ?? 0;
}
export function useVoiceTime(slot: VoiceSlot | null) {
  const read = () => (slot ? voiceTime(slot) : 0);
  return useSyncExternalStore(subscribeTime, read, () => 0);
}
function startClock() {
  if (clock || typeof requestAnimationFrame === "undefined") return;
  const tick = () => {
    clock = 0;
    tickTime();
    if (audio && !audio.paused) clock = requestAnimationFrame(tick);
  };
  clock = requestAnimationFrame(tick);
}

// ---- the one audio element -------------------------------------------------------------------

let audio: HTMLAudioElement | null = null;
let audioSlot: VoiceSlot | null = null;
/** A new message is being loaded: the old one's pause is not a hand pause. */
let switching = false;
let reading: { slot: VoiceSlot; complete: () => void } | undefined;

function finishReading(slot: VoiceSlot) {
  if (!reading || !sameSlot(reading.slot, slot)) return false;
  const { complete } = reading;
  reading = undefined;
  stopVoicePlayback();
  complete();
  return true;
}
function element() {
  if (audio || typeof Audio === "undefined") return audio;
  audio = new Audio();
  audio.preload = "auto";
  // At the app root, outside every screen: nothing that closes takes it along.
  audio.setAttribute("data-voice-player", "");
  audio.hidden = true;
  document.body.append(audio);
  audio.addEventListener("play", () => { switching = false; startClock(); });
  audio.addEventListener("playing", () => { if (state.loading) set({ loading: false }); });
  audio.addEventListener("loadedmetadata", () => {
    if (!audio || !audioSlot) return;
    const at = positions.get(slotKey(audioSlot)) ?? 0;
    if (at && Math.abs(audio.currentTime - at) > 0.25) audio.currentTime = at;
    if (Number.isFinite(audio.duration)) set({ duration: audio.duration });
  });
  audio.addEventListener("timeupdate", () => {
    if (audio && audioSlot && !audio.ended) positions.set(slotKey(audioSlot), audio.currentTime);
    tickTime();
  });
  audio.addEventListener("pause", () => {
    if (!audio || audio.ended || switching) return;
    if (audioSlot) positions.set(slotKey(audioSlot), audio.currentTime);
    // Paused by the system (another app, a headset button): nothing follows.
    if (state.current && audioSlot && sameSlot(state.current, audioSlot)) set({ current: null, auto: false });
    tickTime();
  });
  audio.addEventListener("ended", () => {
    const slot = audioSlot;
    if (!slot) return;
    positions.delete(slotKey(slot));
    tickTime();
    ended(chatOf(slot.chatId), slot);
  });
  audio.addEventListener("error", () => {
    const slot = audioSlot;
    if (slot && audio?.getAttribute("src") && !finishReading(slot)) paused(slot);
  });
  return audio;
}

const chats = new Map<string, Conversation>();
/** The message a tap started, as its bubble had it (a preview's chat may not list it). */
const started = new Map<string, Message>();
/** The chat as the app knows it now (its messages may have changed since play was pressed). */
function chatOf(chatId: string): Conversation | undefined {
  return demo.conversations.find((chat) => chat.id === chatId) ?? chats.get(chatId);
}
function messageOf(slot: VoiceSlot): { chat: Conversation; message: Message } | undefined {
  const chat = chatOf(slot.chatId);
  const message = chat?.messages.find((m) => m.id === slot.messageId) ?? started.get(`${slot.chatId}/${slot.messageId}`);
  return chat && message ? { chat, message } : undefined;
}

/** Load (once decrypted) and play `state.current` on the app's audio element. */
function load() {
  const slot = state.current;
  const player = element();
  if (!slot || !player) return;
  const found = messageOf(slot);
  if (!found) { if (finishReading(slot)) return; set({ current: null, held: null, auto: false, loading: false }); return; }
  const { chat, message } = found;
  // A message that waits for a tap (unknown sender, the auto-download settings) or a protected
  // community voice message isn't started by the one before it.
  if (state.auto && (mediaPolicy(chat, message, slot.index) === "tap"
      || (!!chat.community && chat.community.moderation?.tier !== "off" && message.authorId !== "me"))) {
    if (!finishReading(slot)) set({ current: null, auto: false, held: null, loading: false });
    return;
  }
  const source = chatMediaUrl(chat, message, slot.index, "full");
  if (source.state === "loading") { if (!state.loading) set({ loading: true }); return; }
  if (!source.url) { if (finishReading(slot)) return; set({ current: null, auto: false, held: null, loading: false }); return; }
  if (!audioSlot || !sameSlot(audioSlot, slot) || player.getAttribute("src") !== source.url) {
    if (audioSlot && !player.ended) positions.set(slotKey(audioSlot), player.currentTime);
    audioSlot = slot;
    if (state.auto) positions.delete(slotKey(slot));
    switching = !player.paused;
    player.dataset.voiceMessage = slot.messageId;
    player.src = source.url;
    const item = message.media?.[slot.index];
    set({ duration: item?.duration ?? 0 });
  }
  player.playbackRate = state.speed;
  if (!player.paused) { if (state.loading) set({ loading: false }); return; }
  if (state.loading) set({ loading: false });
  void player.play().catch(() => { switching = false; if (sameSlot(state.current, slot) && !finishReading(slot)) paused(slot); });
}
// Decryption finishing (or any other change) may let the waiting voice message start.
subscribeStore(() => { if (state.current && state.loading) load(); });

/** This voice message starts (a tap): every other one pauses. */
export function playing(slot: VoiceSlot, chat?: Conversation, message?: Message) {
  for (const pause of others) pause();
  if (chat) chats.set(chat.id, chat);
  if (message) started.set(`${slot.chatId}/${slot.messageId}`, message);
  if (!sameSlot(state.current, slot) || state.auto) set({ current: slot, held: slot, auto: false });
  load();
}
/** Use the same audio element for a recording in a mixed read-aloud queue. */
export function playReadAloudVoice(slot: VoiceSlot, chat: Conversation, message: Message, complete: () => void) {
  chats.set(chat.id, chat);
  started.set(`${chat.id}/${message.id}`, message);
  reading = { slot, complete };
  set({ current: slot, held: slot, auto: true });
  load();
}

/** It was paused by hand in its chat: nothing follows (and the mini-player has nothing to hold). */
export function paused(slot: VoiceSlot, keepHeld = false) {
  if (audio && audioSlot && sameSlot(audioSlot, slot) && !audio.paused) audio.pause();
  if (sameSlot(state.current, slot)) set({ current: null, auto: false, loading: false, ...(keepHeld ? {} : { held: null }) });
}

/** The voice message after `slot`, if the next message is one from the same sender. */
export function nextVoice(chat: Conversation, slot: VoiceSlot): VoiceSlot | null {
  const messages = chat.messages;
  const at = messages.findIndex((m) => m.id === slot.messageId);
  if (at < 0) return null;
  const voices = (m: Message) => (m.media ?? []).map((item, index) => ({ item, index })).filter(({ item }) => item.kind === "audio");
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
export function ended(chat: Conversation | undefined, slot: VoiceSlot) {
  if (!sameSlot(state.current, slot) || finishReading(slot)) return;
  function continueWith(next: VoiceSlot | null) {
    if (!sameSlot(state.current, slot)) return;
    set(next ? { current: next, held: next, auto: true } : { current: null, held: null, auto: false, loading: false });
    if (next) load();
  }
  const page = backend().chats?.page;
  const message = messageOf(slot)?.message;
  if (page && chat && message && !chat.request && !chat.messages.some(row => row.id === slot.messageId)) {
    // A long-playing sequence can outlive its mounted page. Read the one following journal row.
    set({ loading: true });
    void page(chat.id, { after: slot.messageId, limit: 1 }).then(rows => {
      if (!sameSlot(state.current, slot)) return;
      const next = nextVoice({ ...chat, messages: [message, ...rows] }, slot);
      if (next && rows[0]?.id === next.messageId) started.set(`${chat.id}/${next.messageId}`, rows[0]);
      continueWith(next);
    }).catch(() => continueWith(null));
  } else continueWith(chat ? nextVoice(chat, slot) : null);
}

/** Seek within a voice message (the playing one moves at once; another keeps it for later). */
export function seekVoice(slot: VoiceSlot, seconds: number) {
  positions.set(slotKey(slot), seconds);
  if (audio && audioSlot && sameSlot(audioSlot, slot) && audio.getAttribute("src")) audio.currentTime = seconds;
  tickTime();
}
export function setVoiceSpeed(speed: number) {
  if (audio) audio.playbackRate = speed;
  set({ speed });
}

/** The mini-player's pause: it stays in the mini-player to be resumed. */
export function pauseHeld() {
  if (state.current) paused(state.current, true);
}
export function resumeHeld() {
  if (!state.held) return;
  if (reading && sameSlot(state.held, reading.slot)) {
    set({ current: state.held, auto: false });
    load();
  } else playing(state.held);
}
/** Stop: nothing plays and the mini-player goes away. */
export function stopVoicePlayback() {
  reading = undefined;
  if (state.current) paused(state.current);
  if (state.held) set({ held: null });
}

/** Other players (read-aloud, post audio) that stop when a voice message starts. */
const others = new Set<() => void>();
export function onVoiceStart(pause: () => void) {
  others.add(pause);
  return () => { others.delete(pause); };
}
export const voiceIsPlaying = () => !!state.current;

// ---- where the chats are: the mini-player shows only outside the playing chat ----------------

let shown: readonly string[] = [];
type VoiceJump = { chatId: string; messageId: string } | null;
let jump = null as VoiceJump;
const placeListeners = new Set<() => void>();
let place: { shown: readonly string[]; jump: VoiceJump } = { shown, jump };
const placeChanged = () => { place = { shown, jump }; for (const l of placeListeners) l(); };
const subscribePlace = (l: () => void) => { placeListeners.add(l); return () => { placeListeners.delete(l); }; };
export function useVoicePlace() {
  return useSyncExternalStore(subscribePlace, () => place, () => place);
}
/** This chat's messages are on screen until the returned function runs. */
export function showingVoiceChat(chatId: string) {
  shown = [...shown, chatId];
  placeChanged();
  return () => {
    const next = [...shown];
    next.splice(next.indexOf(chatId), 1);
    shown = next;
    placeChanged();
  };
}
/** The mini-player was tapped: the chat opens at this message. */
export function requestVoiceJump(chatId: string, messageId: string) {
  jump = { chatId, messageId };
  placeChanged();
}
export function voiceJumpDone() {
  if (!jump) return;
  jump = null;
  placeChanged();
}
