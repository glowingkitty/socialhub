import { useSyncExternalStore } from "react";
import { language } from "#lib/i18n";
import type { Message } from "#lib/types";
import { playVoiceInSpeech, stopVoicePlayback } from "#lib/voice-playback";
import type { DownloadProgress, WorkerRequest, WorkerResponse } from "./model";

export type SpeechSlot = { chatId: string; messageId: string };
type Request = SpeechSlot & { messages: () => Message[] };
type ErrorKind = "download" | "playback" | "remove" | "unavailable";
export interface SpeechState {
  phase: "unknown" | "missing" | "downloading" | "ready" | "removing";
  owner?: SpeechSlot;
  speaking?: SpeechSlot;
  confirmation?: boolean;
  progress?: DownloadProgress;
  error?: ErrorKind;
}

function speechContent(message: Message) {
  if (message.deleted || message.system || message.call || message.callTranscript ||
      (message.expiry && message.expiry.status !== "opened") ||
      (message.expiresAt && Date.parse(message.expiresAt) <= Date.now())) return;
  const voices = (message.media ?? []).flatMap((asset, index) => asset.kind === "audio" ? [index] : []);
  if (voices.length) return { voices };
  const text = message.text.trim();
  if (text) return { text };
}
export function speechText(message: Message) { return speechContent(message)?.text ?? ""; }

const consentKey = "socialhub.speech-model-consent";
let consent = false;
function hasConsent() {
  try { return consent || localStorage.getItem(consentKey) === "1"; }
  catch { return consent; }
}
export const sameSpeech = (a: SpeechSlot | undefined, b: SpeechSlot) => a?.chatId === b.chatId && a.messageId === b.messageId;

let state: SpeechState = { phase: "unknown" };
const listeners = new Set<() => void>();
const get = () => state;
function update(next: SpeechState) { state = next; for (const listener of listeners) listener(); }
function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}
export const useSpeech = () => useSyncExternalStore(subscribe, get, get);

let worker: Worker | undefined;
let queued: Request | undefined;
let audio: AudioContext | undefined;
let active: AbortController | undefined;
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
      active?.abort();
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

function audioPermission() {
  try {
    audio ??= new AudioContext();
    void audio.resume().catch(() => undefined);
  } catch { /* Playback reports unavailable if the browser has no audio context. */ }
}

export function requestSpeech(request?: Request) {
  if (state.phase === "downloading" || state.phase === "removing") return;
  stopSpeech();
  if (request) audioPermission();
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
  if (queued) audioPermission();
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
  active?.abort();
  active = undefined;
  if (state.speaking) update({ ...state, speaking: undefined });
}
export function leaveSpeechChat(chatId?: string) {
  if (state.speaking?.chatId === chatId) stopSpeech();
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

function play(buffer: AudioBuffer, signal: AbortSignal, stillVisible: () => boolean) {
  return new Promise<void>((resolve) => {
    const node = audio!.createBufferSource();
    node.buffer = buffer;
    node.connect(audio!.destination);
    const finish = () => {
      clearInterval(check);
      signal.removeEventListener("abort", stop);
      node.disconnect();
      resolve();
    };
    const stop = () => { node.onended = null; node.stop(); finish(); };
    signal.addEventListener("abort", stop, { once: true });
    node.onended = finish;
    const check = setInterval(() => { if (!stillVisible()) stop(); }, 100);
    node.start();
  });
}

export function stopSpeechForVoice() {
  // Voice playback may interrupt active speech but must leave a pending model download alone.
  stopSpeech();
}

function startSpeech() {
  const request = queued;
  queued = undefined;
  if (!request) return;
  const abort = new AbortController();
  active = abort;
  stopVoicePlayback();
  update({ phase: "ready", speaking: request });
  void (async () => {
    try {
      if (!audio || audio.state !== "running") throw new Error("audio unavailable");
      const messages = request.messages();
      const start = messages.findIndex((message) => message.id === request.messageId);
      if (start < 0) return;
      for (const { id } of messages.slice(start)) {
        abort.signal.throwIfAborted();
        const current = () => request.messages().find((candidate) => candidate.id === id);
        const message = current();
        const content = message && speechContent(message);
        if (!content) continue;
        const slot = { chatId: request.chatId, messageId: id };
        update({ phase: "ready", speaking: slot });
        if (content.voices) {
          for (const index of content.voices) if (!(await playVoiceInSpeech({ ...slot, index }, abort.signal))) return;
          continue;
        }
        const { text } = content;
        if (!text) continue;
        const stillVisible = () => {
          const latest = current();
          return !!latest && speechText(latest) === text;
        };
        for (const part of chunks(text)) {
          const result = await render(part, abort.signal);
          abort.signal.throwIfAborted();
          if (!result) throw new Error("speech synthesis failed");
          if (!stillVisible()) break;
          if (!result.samples.length) continue;
          const buffer = audio.createBuffer(1, result.samples.length, result.rate);
          buffer.copyToChannel(result.samples, 0);
          await play(buffer, abort.signal, stillVisible);
        }
      }
    } catch {
      if (!abort.signal.aborted) update({ phase: "ready", owner: state.speaking, error: "playback" });
    } finally { if (active === abort) stopSpeech(); }
  })();
}
