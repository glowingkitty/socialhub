import { estimatedSpokenOffset } from "#lib/spoken-progress";
import { useSyncExternalStore } from "react";
import { language } from "#lib/i18n";
import { chatMediaUrl } from "#lib/chat-media";
import { subscribeStore } from "#lib/store";
import type { Conversation, Message } from "#lib/types";
import { stopVoicePlayback, type VoiceSlot } from "#lib/voice-playback";
import type { DownloadProgress, WorkerRequest, WorkerResponse } from "./model";

export type SpeechSlot = { chatId: string; messageId: string };
type Request = SpeechSlot & { chat: () => Conversation | undefined; sender: (message: Message) => string };
type ErrorKind = "download" | "playback" | "remove" | "unavailable";
export interface SpeechState {
  phase: "unknown" | "missing" | "downloading" | "ready" | "removing";
  owner?: SpeechSlot;
  speaking?: SpeechSlot;
  paused?: boolean;
  progressChat?: string;
  spoken?: ReadonlyMap<string, { text: string; offset: number }>;
  voiceTimes?: ReadonlyMap<string, number>;
  confirmation?: boolean;
  progress?: DownloadProgress;
  error?: ErrorKind;
}

function speechContent(message: Message) {
  if (message.deleted || message.system || message.call || message.callTranscript || message.callSummary ||
      (message.expiry && (message.expiry.status !== "opened" || (message.expiry.ends_at != null && message.expiry.ends_at <= Date.now()))) ||
      (message.expiresAt && Date.parse(message.expiresAt) <= Date.now())) return;
  const voices = (message.media ?? []).flatMap((asset, index) => asset.kind === "audio" ? [index] : []);
  if (voices.length) return { voices };
  const text = message.text.trim();
  if (text) return { text };
}
export function speechText(message: Message) { return speechContent(message)?.text ?? ""; }
export function canSpeakMessage(message: Message) { return !!speechContent(message); }

const consentKey = "socialhub.speech-model-consent";
let consent = false;
function hasConsent() {
  try { return consent || localStorage.getItem(consentKey) === "1"; }
  catch { return consent; }
}
export const sameSpeech = (a: SpeechSlot | undefined, b: SpeechSlot) => a?.chatId === b.chatId && a.messageId === b.messageId;

let state: SpeechState = { phase: "unknown" };
const listeners = new Set<() => void>();
export const speechProgress = () => state;
function update(next: SpeechState) { state = next; for (const listener of listeners) listener(); }
function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}
export const useSpeech = () => useSyncExternalStore(subscribe, speechProgress, speechProgress);

let worker: Worker | undefined;
let queued: Request | undefined;
let audio: HTMLAudioElement | undefined;
let active: {
  request: Request;
  ids: string[];
  index: number;
  paused: boolean;
  clip?: AbortController;
} | undefined;
let serial = 0;
const pending = new Map<number, (response?: Extract<WorkerResponse, { type: "audio" }>) => void>();

function send(message: WorkerRequest) {
  if (!worker) {
    worker = new Worker(new URL("./read-aloud.worker.ts", import.meta.url), { type: "module" });
    worker.onmessage = ({ data }: MessageEvent<WorkerResponse>) => receive(data);
    worker.onerror = () => {
      worker?.terminate();
      worker = undefined;
      checking = false;
      stopSpeech();
      for (const resolve of pending.values()) resolve();
      pending.clear();
      queued = undefined;
      update({ phase: "missing", owner: state.owner, error: "unavailable" });
    };
  }
  worker.postMessage(message);
}

let checking = false;
export function checkSpeechModel() {
  if (state.phase !== "unknown" || checking) return;
  checking = true;
  send({ type: "status" });
}

export function requestSpeech(request?: Request) {
  if (state.phase === "downloading" || state.phase === "removing") return;
  stopSpeech();
  queued = request;
  switch (state.phase) {
    case "ready": startSpeech(); break;
    case "unknown": checkSpeechModel(); break;
    case "missing": showConsentOrResume(); break;
  }
}

function showConsentOrResume() {
  const owner = queued && { chatId: queued.chatId, messageId: queued.messageId };
  if (hasConsent()) beginDownload(owner);
  else update({ phase: "missing", owner, confirmation: true });
}

export function confirmSpeechDownload() {
  if (!state.confirmation) return;
  consent = true;
  try { localStorage.setItem(consentKey, "1"); } catch { /* This session still remembers. */ }
  beginDownload(state.owner);
}
function beginDownload(owner?: SpeechSlot) {
  update({ phase: "downloading", owner, progress: { bytes: 0, speed: 0, waiting: false } });
  send({ type: "download" });
}

export function dismissSpeechDownload() {
  if (!state.confirmation) return;
  queued = undefined;
  update({ phase: "missing" });
}
export function cancelSpeechDownload() {
  queued = undefined;
  send({ type: "cancel" });
}
export function removeSpeechModel() {
  if (state.phase !== "ready") return;
  stopSpeech();
  update({ phase: "removing" });
  send({ type: "remove" });
}

let requestedStatus = false;
export function openSpeechFromSettings() {
  if (state.phase === "unknown") {
    requestedStatus = true;
    checkSpeechModel();
  } else requestSpeech();
}

function receive(data: WorkerResponse) {
  switch (data.type) {
    case "status":
      checking = false;
      if (state.phase !== "unknown") break;
      update({ phase: data.installed ? "ready" : "missing" });
      if (queued || requestedStatus) {
        requestedStatus = false;
        if (data.installed) startSpeech();
        else showConsentOrResume();
      }
      break;
    case "removed": update({ phase: "missing" }); break;
    case "progress":
      if (state.phase === "downloading") update({ ...state, progress: data.progress });
      break;
    case "downloaded":
      update({ phase: "ready" });
      startSpeech();
      break;
    case "cancelled": update({ phase: "missing" }); break;
    case "audio": pending.get(data.id)?.(data); break;
    case "error":
      if (data.operation === "synthesize") {
        pending.get(data.id!)?.();
        break;
      }
      queued = undefined;
      requestedStatus = false;
      checking = false;
      update({ phase: data.operation === "remove" ? "ready" : "missing", owner: state.owner,
        error: data.operation === "status" ? "unavailable" : data.operation });
      break;
  }
}

export function stopSpeech() {
  const previous = active;
  active = undefined;
  previous?.clip?.abort();
  if (previous) {
    for (const action of mediaActions) setMediaAction(action, null);
    if (navigator.mediaSession) {
      navigator.mediaSession.metadata = null;
      navigator.mediaSession.playbackState = "none";
    }
  }
  if (state.speaking) update({ ...state, speaking: undefined, paused: undefined });
}
export function leaveSpeechChat(chatId?: string) {
  if (state.speaking?.chatId === chatId) stopSpeech();
  if (state.progressChat === chatId) update({ ...state, progressChat: undefined, spoken: undefined, voiceTimes: undefined });
  if (state.owner?.chatId === chatId && state.confirmation) dismissSpeechDownload();
  if (state.phase !== "downloading" && queued?.chatId === chatId) queued = undefined;
}

function chunks(text: string) {
  const parts: string[] = [];
  let rest = text;
  while (rest.length) {
    const prefix = rest.slice(0, 240);
    const split = rest.length > 240 ? prefix.search(/\s\S*$/) : -1;
    const end = split > 0 ? split + 1 : prefix.length;
    parts.push(rest.slice(0, end).trim());
    rest = rest.slice(end);
  }
  return parts.filter(Boolean);
}

function render(text: string, signal: AbortSignal) {
  const id = ++serial;
  return new Promise<Extract<WorkerResponse, { type: "audio" }> | undefined>((resolve) => {
    const finish = (response?: Extract<WorkerResponse, { type: "audio" }>) => {
      signal.removeEventListener("abort", cancel);
      pending.delete(id);
      resolve(response);
    };
    const cancel = () => finish();
    pending.set(id, finish);
    signal.addEventListener("abort", cancel, { once: true });
    send({ type: "synthesize", id, text, language: language().split("-")[0] });
  });
}

const mediaActions = ["play", "pause", "nexttrack", "previoustrack"] as const;

function setMediaAction(action: typeof mediaActions[number], handler: MediaSessionActionHandler | null) {
  try { navigator.mediaSession?.setActionHandler(action, handler); }
  catch { /* The browser may expose only a subset of transport controls. */ }
}

function transportState() {
  if (navigator.mediaSession) navigator.mediaSession.playbackState = active?.paused ? "paused" : "playing";
}

function pause() {
  if (!active) return;
  if (!active.paused) update({ ...state, paused: true });
  active.paused = true;
  audio?.pause();
  transportState();
}

export function resumeSpeech() {
  if (!active?.paused) return;
  active.paused = false;
  update({ ...state, paused: false });
  if (audio?.src) {
    const clip = active.clip;
    void audio.play().catch(() => { if (active?.clip === clip) pause(); });
  }
  transportState();
}

function findMessage(chain: NonNullable<typeof active>, direction: number) {
  const messages = chain.request.chat()?.messages;
  for (let i = chain.index + direction; i >= 0 && i < chain.ids.length; i += direction) {
    const message = messages?.find(({ id }) => id === chain.ids[i]);
    if (message && speechContent(message)) return i;
  }
  return -1;
}

function skip(direction: number) {
  if (!active) return;
  const index = findMessage(active, direction);
  if (index >= 0) playMessage(active, index);
}

function wave(samples: Float32Array, rate: number) {
  const bytes = new ArrayBuffer(44 + samples.length * 2);
  const view = new DataView(bytes);
  const tag = (offset: number, value: string) => {
    for (let i = 0; i < value.length; i++) view.setUint8(offset + i, value.charCodeAt(i));
  };
  tag(0, "RIFF"); view.setUint32(4, bytes.byteLength - 8, true);
  tag(8, "WAVE"); tag(12, "fmt "); view.setUint32(16, 16, true);
  view.setUint16(20, 1, true); view.setUint16(22, 1, true);
  view.setUint32(24, rate, true); view.setUint32(28, rate * 2, true);
  view.setUint16(32, 2, true); view.setUint16(34, 16, true);
  tag(36, "data"); view.setUint32(40, samples.length * 2, true);
  for (let i = 0; i < samples.length; i++) {
    view.setInt16(44 + i * 2, Math.max(-1, Math.min(1, samples[i])) * 32767, true);
  }
  return new Blob([bytes], { type: "audio/wav" });
}

function voiceSource(chat: Conversation, message: Message, index: number, signal: AbortSignal) {
  return new Promise<string | undefined>((resolve) => {
    const finish = (url?: string) => {
      signal.removeEventListener("abort", cancel);
      unsubscribe();
      resolve(url);
    };
    const cancel = () => finish();
    const check = () => {
      const entry = chatMediaUrl(chat, message, index, "full");
      if (entry.url || entry.state !== "loading") finish(entry.url);
    };
    const unsubscribe = subscribeStore(check);
    signal.addEventListener("abort", cancel, { once: true });
    if (signal.aborted) cancel();
    else check();
  });
}

function play(url: string, signal: AbortSignal, stillAvailable: () => boolean, progress: (time: number, duration: number) => void) {
  signal.throwIfAborted();
  if (!audio) {
    audio = new Audio();
    audio.hidden = true;
    audio.dataset.readAloudAudio = "";
    document.body.append(audio);
  }
  const element = audio;
  return new Promise<void>((resolve, reject) => {
    let finished = false;
    const finish = (error?: Error) => {
      if (finished) return;
      finished = true;
      clearInterval(check);
      signal.removeEventListener("abort", stop);
      element.onended = element.onerror = element.onpause = element.ontimeupdate = null;
      element.pause();
      element.removeAttribute("src");
      element.load();
      if (error) reject(error);
      else resolve();
    };
    const stop = () => finish();
    const check = setInterval(() => { if (!stillAvailable()) stop(); }, 100);
    signal.addEventListener("abort", stop, { once: true });
    element.ontimeupdate = () => progress(element.currentTime, element.duration);
    element.onended = () => { progress(Infinity, element.duration); stop(); };
    element.onerror = () => finish(new Error("audio unavailable"));
    element.onpause = () => { if (!element.ended && element.paused) pause(); };
    element.src = url;
    if (!active?.paused) {
      void element.play().catch((error: unknown) => {
        if (finished) return;
        // A system pause can cancel an in-flight play request.
        if (error instanceof DOMException && error.name === "AbortError") return;
        if (error instanceof DOMException && error.name === "NotAllowedError") pause();
        else finish(new Error("audio unavailable"));
      });
    }
  });
}

export const voiceProgressKey = (messageId: string, index: number) => JSON.stringify([messageId, index]);

export function stopSpeechForVoice(slot: VoiceSlot) {
  // Voice playback may interrupt active speech but must leave a pending model download alone.
  stopSpeech();
  if (state.progressChat === slot.chatId && state.voiceTimes?.has(voiceProgressKey(slot.messageId, slot.index))) {
    const voiceTimes = new Map(state.voiceTimes);
    voiceTimes.delete(voiceProgressKey(slot.messageId, slot.index));
    update({ ...state, voiceTimes });
  }
}

function playMessage(chain: NonNullable<typeof active>, index: number) {
  chain.clip?.abort();
  const clip = new AbortController();
  const { signal } = clip;
  chain.clip = clip;
  chain.index = index;
  const { request } = chain;
  const id = chain.ids[index];
  const chat = request.chat();
  const current = () => request.chat()?.messages.find((message) => message.id === id);
  const message = current();
  const content = message && speechContent(message);
  const advance = () => {
    const next = findMessage(chain, 1);
    if (next >= 0) playMessage(chain, next);
    else stopSpeech();
  };
  if (!chat || !message || !content) { advance(); return; }
  const spoken = new Map(state.spoken);
  if (content.text !== undefined) spoken.set(id, { text: content.text, offset: 0 });
  const voiceTimes = new Map(state.voiceTimes);
  for (const attachment of content.voices ?? []) voiceTimes.delete(voiceProgressKey(id, attachment));
  update({ phase: "ready", progressChat: request.chatId, spoken, voiceTimes,
    speaking: { chatId: request.chatId, messageId: id }, paused: chain.paused });
  if (navigator.mediaSession && typeof MediaMetadata !== "undefined") {
    navigator.mediaSession.metadata = new MediaMetadata({ title: request.sender(message) });
    transportState();
  }
  setMediaAction("nexttrack", findMessage(chain, 1) >= 0 ? () => skip(1) : null);
  setMediaAction("previoustrack", findMessage(chain, -1) >= 0 ? () => skip(-1) : null);

  void (async () => {
    try {
      if (content.voices) {
        for (const attachment of content.voices) {
          const stillAvailable = () => {
            const latest = current();
            return !!latest && latest.media?.[attachment] === message.media?.[attachment] &&
              speechContent(latest)?.voices?.includes(attachment) === true;
          };
          const url = await voiceSource(chat, message, attachment, signal);
          if (url && stillAvailable()) {
            const key = voiceProgressKey(id, attachment);
            update({ ...state, voiceTimes: new Map(state.voiceTimes).set(key, 0) });
            await play(url, signal, stillAvailable, (time) => {
              update({ ...state, voiceTimes: new Map(state.voiceTimes).set(key, time) });
            });
          }
          signal.throwIfAborted();
        }
      } else {
        const { text } = content;
        const stillAvailable = () => {
          const latest = current();
          return !!latest && speechText(latest) === text;
        };
        let offset = 0;
        const showProgress = (end: number) => {
          if (state.spoken?.get(id)?.offset === end) return;
          update({ ...state, spoken: new Map(state.spoken).set(id, { text, offset: end }) });
        };
        for (const part of chunks(text)) {
          const start = text.indexOf(part, offset);
          offset = start + part.length;
          const result = await render(part, signal);
          signal.throwIfAborted();
          if (!result) throw new Error("speech synthesis failed");
          if (!stillAvailable()) break;
          if (!result.samples.length) continue;
          const url = URL.createObjectURL(wave(result.samples, result.rate));
          const wordEnds = Array.from(part.matchAll(/\S+/gu), (word) => word.index + word[0].length);
          try { await play(url, signal, stillAvailable, (time, duration) => {
            const end = estimatedSpokenOffset(wordEnds, time, duration);
            if (end > 0) showProgress(start + end);
          }); }
          finally { URL.revokeObjectURL(url); }
        }
      }
      if (!signal.aborted) advance();
    } catch {
      if (!signal.aborted) {
        update({ phase: "ready", owner: state.speaking, error: "playback" });
        stopSpeech();
      }
    }
  })();
}

function startSpeech() {
  const request = queued;
  queued = undefined;
  if (!request) return;
  const messages = request.chat()?.messages ?? [];
  const start = messages.findIndex((message) => message.id === request.messageId);
  if (start < 0) return;
  stopVoicePlayback();
  update({ ...state, spoken: undefined, voiceTimes: undefined });
  active = { request, ids: messages.slice(start).map(({ id }) => id), index: 0, paused: false };
  setMediaAction("play", resumeSpeech);
  setMediaAction("pause", pause);
  playMessage(active, 0);
}
