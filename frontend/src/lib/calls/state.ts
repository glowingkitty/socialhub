/**
 * Call state for the UI (docs/specs/calls.md): one call at a time, full screen or minimised (the
 * chat header's compact control in its chat, the top pill everywhere else). The engines do the work: `engine.ts` (WebRTC with frame
 * encryption; keys and sealed signalling in the shared Rust core) for accounts, `demo.ts`
 * (simulated, nothing leaves the browser) for the demo.
 */
import { observable } from "#lib/store";
import { callAllowed } from "#lib/voice-session";
import type { Transcribe } from "./transcribe";

export type CallMedia = "audio" | "video";
export type CallPhase = "calling" | "ringing" | "incoming" | "connecting" | "active" | "ended";
/** Why a call ended, as shown on the call screen. */
export type CallEnd =
  | "completed" | "declined" | "missed" | "cancelled" | "busy" | "failed"
  | "answered_elsewhere" | "unsupported" | "not_allowed" | "microphone" | "guest_limit";

export interface CallCode {
  emoji: string[];
  names: string[];
}
export interface CallView {
  id: string;
  chatId: string;
  /** The other person (app person id). */
  personId: string;
  title: string;
  direction: "outgoing" | "incoming";
  media: CallMedia;
  phase: CallPhase;
  /** When media started flowing (ms since epoch). */
  startedAt: number | null;
  muted: boolean;
  /** Media goes through the relay (both IP addresses hidden from each other). */
  relayed: boolean | null;
  /** The four-emoji security code, once both sides' keys and DTLS fingerprints are known. */
  code: CallCode | null;
  /**
   * The call runs on keys from the hybrid post-quantum suite with AES-256 media: from the chat's
   * state at first, then from the core's `call_keys` answer (lib/encryption-label.ts).
   */
  postQuantum?: boolean;
  ended: CallEnd | null;
  /** This device's camera is on (front `user` or back `environment`). */
  camera: boolean;
  facing: "user" | "environment";
  /** More than one camera: the switch button shows. */
  canSwitch: boolean;
  /** This device shares its screen. */
  screen: boolean;
  /** The other side's camera, screen and microphone (from their `media` signals). */
  remoteCamera: boolean;
  remoteScreen: boolean;
  remoteMuted: boolean;
  /** Camera and screen sharing are allowed (no guest in the call; the server says). */
  videoAllowed: boolean;
  /** Live media for the call view (not stored, not sent): own camera, their camera and screen. */
  streams: { local: MediaStream | null; camera: MediaStream | null; screen: MediaStream | null };
  /** The demo's simulated call. */
  demo?: boolean;
  /**
   * Call transcription consent (transcribe.ts), once the call runs, and this device's participant
   * id in it. The web never transcribes itself (browser speech recognition sends audio away): it
   * shows the state and the glow, answers the prompt and can stop it (`canTranscribe` false).
   */
  transcribe?: Transcribe;
  me?: string;
  canTranscribe?: boolean;
}

export interface CallEngine {
  start(chatId: string, media: CallMedia): Promise<void>;
  /** `video: false` answers a video call without the camera. */
  accept(video?: boolean): Promise<void>;
  decline(): Promise<void>;
  hangUp(): Promise<void>;
  setMuted(muted: boolean): void;
  setCamera(on: boolean): Promise<void>;
  switchCamera(): Promise<void>;
  setScreen(on: boolean): Promise<void>;
  /** Call transcription: the toggle (start, decline or stop) and the prompt's answers. */
  transcribe?(action: "toggle" | "allow" | "decline"): void;
}

export const calls = observable({
  current: null as CallView | null,
  minimized: false,
  /** Settings → Privacy: "Always relay calls to hide my IP address". */
  alwaysRelay: false,
});

let engine: CallEngine | null = null;
export function installCallEngine(next: CallEngine) {
  engine = next;
}
export function callEngine() {
  return engine;
}

/** "0:42", "12:03", "1:02:05". */
export function formatDuration(seconds: number) {
  const s = Math.max(0, Math.floor(seconds));
  const mm = Math.floor(s / 60) % 60;
  const ss = String(s % 60).padStart(2, "0");
  return s >= 3600 ? `${Math.floor(s / 3600)}:${String(mm).padStart(2, "0")}:${ss}` : `${Math.floor(s / 60)}:${ss}`;
}

/** The status line under the name. */
export function callStatus(call: CallView, now: number): string {
  if (call.phase === "ended") return endText(call.ended);
  if (call.phase === "calling") return "Calling…";
  if (call.phase === "ringing") return "Ringing…";
  if (call.phase === "incoming") return call.media === "video" ? "Incoming video call" : "Incoming voice call";
  if (call.phase === "connecting") return "Connecting…";
  return formatDuration(call.startedAt ? (now - call.startedAt) / 1000 : 0);
}
export function endText(end: CallEnd | null): string {
  switch (end) {
    case "declined": return "Declined";
    case "missed": return "No answer";
    case "cancelled": return "Call cancelled";
    case "busy": return "Busy";
    case "failed": return "Call failed. Check your connection and try again.";
    case "answered_elsewhere": return "Answered on another device";
    case "unsupported": return "This browser can’t make end-to-end encrypted calls.";
    case "not_allowed": return "You can only call people you’re connected with.";
    case "guest_limit": return "This guest reached the daily call limit. Try again tomorrow or create a free account.";
    case "microphone": return "SocialHub needs your microphone for calls.";
    default: return "Call ended";
  }
}

/** Screen-reader text for the security code: "dog, moon, key, train". */
export function codeLabel(code: CallCode) {
  return `Security code: ${code.names.join(", ")}`;
}

export async function startCall(chatId: string, media: CallMedia = "audio") {
  if (!engine || (calls.current && calls.current.phase !== "ended")) return;
  // A voice message is being recorded: finish it first (voice-session.ts).
  if (!callAllowed()) return;
  calls.minimized = false;
  await engine.start(chatId, media);
}
export const acceptCall = (video = true) => (callAllowed() ? engine?.accept(video) : undefined);
export const declineCall = () => engine?.decline();
export const hangUp = () => engine?.hangUp();
export function toggleMute() {
  const call = calls.current;
  if (!call || call.phase === "ended") return;
  call.muted = !call.muted;
  engine?.setMuted(call.muted);
}
export async function toggleCamera() {
  const call = calls.current;
  if (!call || call.phase === "ended" || !call.videoAllowed) return;
  await engine?.setCamera(!call.camera);
}
export const switchCamera = () => engine?.switchCamera();
/** The Transcribe toggle and the consent prompt's Allow / Decline. */
export function transcribeCall(action: "toggle" | "allow" | "decline") {
  if (calls.current?.phase !== "active") return;
  engine?.transcribe?.(action);
}
export async function toggleScreen() {
  const call = calls.current;
  if (!call || call.phase !== "active" || !call.videoAllowed) return;
  await engine?.setScreen(!call.screen);
}
/**
 * Screen sharing: `yes` on desktop browsers with getDisplayMedia; `mobile` where the browser can't
 * share its screen (iPhone, iPad, Android: the button hides with a short note); `no` otherwise.
 */
export function screenShareSupport(): "yes" | "mobile" | "no" {
  if (typeof navigator === "undefined") return "no";
  const mobile = /iPhone|iPad|iPod|Android/i.test(navigator.userAgent) || (navigator.maxTouchPoints > 1 && /Macintosh/.test(navigator.userAgent));
  if (mobile) return "mobile";
  return typeof navigator.mediaDevices?.getDisplayMedia === "function" ? "yes" : "no";
}
/** A call is running (or ringing) in this chat. */
export function callInChat(chatId: string) {
  const call = calls.current;
  return !!call && call.chatId === chatId && call.phase !== "ended" && call.phase !== "incoming";
}

export function minimizeCall() {
  if (calls.current && calls.current.phase !== "incoming") calls.minimized = true;
}
export function restoreCall() {
  calls.minimized = false;
}
/** Close the ended call's screen. */
export function dismissCall() {
  if (calls.current?.phase === "ended") calls.current = null;
  calls.minimized = false;
}
/** A call screen or incoming sheet is up (the bottom tab bar hides). */
export function callScreenOpen() {
  return !!calls.current && !calls.minimized;
}

const RELAY_KEY = "socialhub-calls-always-relay";
export function loadRelaySetting(stored?: unknown) {
  if (typeof stored === "boolean") {
    calls.alwaysRelay = stored;
    return;
  }
  try {
    calls.alwaysRelay = localStorage.getItem(RELAY_KEY) === "1";
  } catch {
    /* Private mode: the default (off for people met in person). */
  }
}
export function saveRelaySetting(value: boolean) {
  calls.alwaysRelay = value;
  try {
    localStorage.setItem(RELAY_KEY, value ? "1" : "0");
  } catch {
    /* Kept for this page only. */
  }
}

/** A call's length in the history: "48 s", "4 min 12 s", "4 min", "1 h 2 min" (core `call_duration`). */
export function callDuration(seconds: number) {
  const s = Math.max(0, Math.round(seconds));
  if (s < 60) return `${s} s`;
  if (s < 3600) return s % 60 ? `${Math.floor(s / 60)} min ${s % 60} s` : `${s / 60} min`;
  const m = Math.floor((s % 3600) / 60);
  return m ? `${Math.floor(s / 3600)} h ${m} min` : `${Math.floor(s / 3600)} h`;
}
/**
 * The history line of a call, from its record (core `call_line`, same wording). Every line says
 * whether it was a voice or a video call (owner, 5 Dec 2026): "Voice call · Outgoing · 3 min",
 * "Video call cancelled". With `outgoing`, a finished call also names its direction.
 */
export function callLabel(call: { media: "audio" | "video"; outcome: string; seconds: number; outgoing?: boolean }) {
  const kind = call.media === "video" ? "video call" : "voice call";
  const title = call.media === "video" ? "Video call" : "Voice call";
  switch (call.outcome) {
    case "started": return `${title} started`;
    case "completed": return call.outgoing === undefined
      ? `${title} · ${callDuration(call.seconds)}`
      : `${title} · ${call.outgoing ? "Outgoing" : "Incoming"} · ${callDuration(call.seconds)}`;
    case "declined": return `Declined ${kind}`;
    case "cancelled": return `${title} cancelled`;
    case "busy": return `${title} · busy`;
    case "failed": return `${title} failed`;
    default: return `Missed ${kind}`;
  }
}
