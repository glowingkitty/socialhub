/**
 * Call state for the UI (docs/specs/calls.md): one call at a time, shown full screen or as a
 * floating picture-in-picture tile. The engines do the work: `engine.ts` (WebRTC with frame
 * encryption; keys and sealed signalling in the shared Rust core) for accounts, `demo.ts`
 * (simulated, nothing leaves the browser) for the demo.
 */
import { observable } from "#lib/store";
import { callAllowed } from "#lib/voice-session";

export type CallMedia = "audio";
export type CallPhase = "calling" | "ringing" | "incoming" | "connecting" | "active" | "ended";
/** Why a call ended, as shown on the call screen. */
export type CallEnd =
  | "completed" | "declined" | "missed" | "cancelled" | "busy" | "failed"
  | "answered_elsewhere" | "unsupported" | "not_allowed" | "microphone";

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
  ended: CallEnd | null;
  /** The demo's simulated call. */
  demo?: boolean;
}

export interface CallEngine {
  start(chatId: string): Promise<void>;
  accept(): Promise<void>;
  decline(): Promise<void>;
  hangUp(): Promise<void>;
  setMuted(muted: boolean): void;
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
  if (call.phase === "incoming") return "Incoming voice call";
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
    case "microphone": return "SocialHub needs your microphone for calls.";
    default: return "Call ended";
  }
}

/** Screen-reader text for the security code: "dog, moon, key, train". */
export function codeLabel(code: CallCode) {
  return `Security code: ${code.names.join(", ")}`;
}

export async function startCall(chatId: string) {
  if (!engine || (calls.current && calls.current.phase !== "ended")) return;
  // A voice message is being recorded: finish it first (voice-session.ts).
  if (!callAllowed()) return;
  calls.minimized = false;
  await engine.start(chatId);
}
export const acceptCall = () => (callAllowed() ? engine?.accept() : undefined);
export const declineCall = () => engine?.decline();
export const hangUp = () => engine?.hangUp();
export function toggleMute() {
  const call = calls.current;
  if (!call || call.phase === "ended") return;
  call.muted = !call.muted;
  engine?.setMuted(call.muted);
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

/** A call's length in the history: "48 s", "4 min", "1 h 2 min" (core `call_duration`). */
export function callDuration(seconds: number) {
  const s = Math.max(0, Math.round(seconds));
  if (s < 60) return `${s} s`;
  const minutes = Math.floor((s + 30) / 60);
  if (minutes < 60) return `${minutes} min`;
  return minutes % 60 ? `${Math.floor(minutes / 60)} h ${minutes % 60} min` : `${minutes / 60} h`;
}
/** The history line of a call, from its record (core `call_line`, same wording). */
export function callLabel(call: { media: "audio" | "video"; outcome: string; seconds: number }) {
  const kind = call.media === "video" ? "video call" : "voice call";
  const title = call.media === "video" ? "Video call" : "Voice call";
  switch (call.outcome) {
    case "completed": return `${title} · ${callDuration(call.seconds)}`;
    case "declined": return `Declined ${kind}`;
    case "cancelled": return "Call cancelled";
    case "busy": return `${title} · busy`;
    case "failed": return "Call failed";
    default: return `Missed ${kind}`;
  }
}
