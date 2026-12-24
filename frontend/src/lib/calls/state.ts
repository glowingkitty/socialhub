/**
 * Call state for the UI (docs/specs/calls.md): one call at a time, full screen or minimised (the
 * chat header's compact control in its chat, the top pill everywhere else). The engines do the work: `engine.ts` (WebRTC with frame
 * encryption; keys and sealed signalling in the shared Rust core) for accounts, `demo.ts`
 * (simulated, nothing leaves the browser) for the demo.
 */
import { t } from "#lib/i18n";
import { formatClock } from "#lib/i18n/format";
import { observable } from "#lib/store";
import { pauseForCall } from "#lib/voice-session";
import { connectTone, unlockCallAudio } from "./ringtone";
import type { Transcribe } from "./transcribe";

export type CallMedia = "audio" | "video";
export type CallPhase = "calling" | "ringing" | "incoming" | "connecting" | "active" | "ended";
/** Why a call ended, as shown on the call screen. */
export type CallEnd =
  | "completed" | "declined" | "missed" | "cancelled" | "busy" | "failed"
  | "answered_elsewhere" | "unsupported" | "not_allowed" | "microphone" | "guest_limit"
  /** Group calls: every seat is taken, the call ended before you joined, nobody joined. */
  | "call_full" | "call_gone" | "nobody_joined"
  /** The call never connected: this device couldn't reach the call server or its relay, or the
   *  two devices couldn't reach each other (also when the other side reports it). */
  | "network_server" | "network_peer";

/** Ends that mean the network kept the call from connecting (shown with a reason, kept on screen). */
export const NETWORK_ENDS: ReadonlySet<CallEnd> = new Set<CallEnd>(["network_server", "network_peer"]);
/** A call this device couldn't start (the server or the browser refused before it rang): a guest
 * over today's minutes, someone you haven't met, no microphone, no call support. */
export const REFUSED_ENDS: ReadonlySet<CallEnd> = new Set<CallEnd>(["guest_limit", "not_allowed", "microphone", "unsupported"]);
/** Ended calls whose screen stays with the reason until closed (every other ended call closes at
 * once, owner 18 Dec 2026): the network kept it from connecting, or it could not start at all. */
export function keepsReason(view: CallView | null | undefined): boolean {
  return !!view && view.phase === "ended" && !view.startedAt && !!view.ended
    && (NETWORK_ENDS.has(view.ended) || REFUSED_ENDS.has(view.ended));
}

/**
 * Group call seats (Marco, 6 Dec 2026; the server's `limits.calls.group_video`/`group_audio` and
 * its answers win): up to 3 people send video (each device then sends two video streams in the
 * mesh), up to 6 people in a call with audio only beyond the video seats.
 */
export const GROUP_SEATS = { video: 3, total: 6 } as const;

/** Someone in a group call as this device sees them (also this device, `self`). */
export interface CallParticipant {
  /** Participant id (`account:join`); "me" in the demo. */
  id: string;
  /** App person id ("me" for this device). */
  personId: string;
  name: string;
  self?: boolean;
  /** Holds one of the video seats (sends and receives video). */
  video: boolean;
  /** Their camera is on (and reaches this device). */
  camera: boolean;
  muted: boolean;
  /** The connection to them (this device's own tile is always `connected`). */
  state: "connecting" | "connected" | "reconnecting";
  /** Talking right now (audio level), for the tile's ring. */
  speaking?: boolean;
  /** Their camera (not stored, not sent). */
  stream: MediaStream | null;
}
/** A group call's extra state on the call view. */
export interface GroupCallState {
  /** Everyone in the call, this device first. */
  participants: CallParticipant[];
  videoSeats: number;
  maxParticipants: number;
  /** Who started it (app person id), for the incoming sheet. */
  starterId: string;
  starterName: string;
  /** Incoming sheet: the video seats are full (or a join with video was refused), so the main
   *  button joins with audio only. */
  videoFull: boolean;
  /** "Group calls are mesh" today; the server's `transport` (the SFU switch point). */
  transport: "mesh";
}
/** A group call running in one of your groups (the Join button and the chat list's phone). */
export interface RunningGroupCall {
  id: string;
  chatId: string;
  media: CallMedia;
  count: number;
  videoCount: number;
  /** This account is in it (on this or another device). */
  joined: boolean;
}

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
  /** Group calls (mesh): the participants and seats. One-to-one calls leave it out. */
  group?: GroupCallState;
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
  /** Join a running group call (from the chat's Join button), with or without video. */
  join?(chatId: string, media: CallMedia): Promise<void>;
  /**
   * "Leave a message" (leave-message.ts): end the unanswered outgoing call like Hang up, but hand
   * its open microphone and camera to the caller instead of stopping them (null: none open).
   */
  leaveMessage?(): Promise<MediaStream | null>;
}

export const calls = observable({
  current: null as CallView | null,
  minimized: false,
  /** Settings → Privacy: "Always relay calls to hide my IP address". */
  alwaysRelay: false,
  /** Group calls running in your groups, by chat id (from the server; the demo simulates). */
  running: {} as Record<string, RunningGroupCall>,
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
  return formatClock(seconds);
}

/** The status line under the name. */
export function callStatus(call: CallView, now: number): string {
  if (call.phase === "ended") return endText(call.ended);
  if (call.group) return groupStatus(call, now);
  if (call.phase === "calling") return t("calls.statusCalling");
  if (call.phase === "ringing") return t("calls.statusRinging");
  if (call.phase === "incoming") return call.media === "video" ? t("calls.statusIncomingVideo") : t("calls.statusIncomingVoice");
  if (call.phase === "connecting") return t("calls.statusConnecting");
  return formatDuration(call.startedAt ? (now - call.startedAt) / 1000 : 0);
}
/** "3 people", "Just you" for a group call's header. */
export function peopleCount(count: number) {
  return count <= 1 ? t("calls.groupJustYou") : t("calls.groupPeople", { count });
}
function groupStatus(call: CallView, now: number): string {
  const g = call.group!;
  if (call.phase === "incoming") {
    if (g.videoFull && call.media === "video") return t("calls.groupVideoFull");
    return call.media === "video" ? t("calls.groupIncomingVideo") : t("calls.groupIncomingVoice");
  }
  if (call.phase === "calling" || call.phase === "ringing") return t("calls.groupRinging");
  if (call.phase === "connecting") return t("calls.groupJoining");
  const others = g.participants.filter((p) => !p.self).length;
  if (!others) return call.startedAt ? t("calls.groupWaitingTime", { time: formatDuration((now - call.startedAt) / 1000) }) : t("calls.groupWaiting");
  return `${peopleCount(g.participants.length)} · ${formatDuration(call.startedAt ? (now - call.startedAt) / 1000 : 0)}`;
}
/** The incoming group sheet's line: "Lena is calling the group". */
export function groupCaller(call: CallView) {
  return call.group ? t("calls.groupCaller", { name: call.group.starterName }) : "";
}
export function endText(end: CallEnd | null): string {
  switch (end) {
    case "declined": return t("calls.endDeclined");
    case "missed": return t("calls.endNoAnswer");
    case "cancelled": return t("calls.endCancelled");
    case "busy": return t("calls.endBusy");
    case "failed": return t("calls.endFailed");
    case "network_server": return t("calls.endNetworkServer");
    case "network_peer": return t("calls.endNetworkPeer");
    case "answered_elsewhere": return t("calls.endAnsweredElsewhere");
    case "unsupported": return t("calls.endUnsupported");
    case "not_allowed": return t("calls.needMet");
    case "guest_limit": return t("calls.endGuestLimit");
    case "microphone": return t("calls.endMicrophone");
    case "call_full": return t("calls.endGroupFull", { count: GROUP_SEATS.total });
    case "call_gone": return t("calls.endGroupGone");
    case "nobody_joined": return t("calls.endNobodyJoined");
    default: return t("calls.endEnded");
  }
}

/** Screen-reader text for the security code: "dog, moon, key, train". */
export function codeLabel(code: CallCode) {
  return t("calls.a11ySecurityCode", { words: code.names.join(", ") });
}

export async function startCall(chatId: string, media: CallMedia = "audio") {
  if (!engine || (calls.current && calls.current.phase !== "ended")) return;
  // In the tap that starts the call, so the ringback may play (autoplay rules; ringtone.ts).
  unlockCallAudio();
  // A voice message being recorded pauses and keeps its draft (voice-session.ts).
  pauseForCall();
  calls.minimized = false;
  await engine.start(chatId, media);
}
export const acceptCall = (video = true) => {
  unlockCallAudio();
  pauseForCall();
  return engine?.accept(video);
};
/** Join the group call running in a chat (its Join button). */
export async function joinCall(chatId: string, media: CallMedia = "audio") {
  if (!engine?.join || (calls.current && calls.current.phase !== "ended") ) return;
  pauseForCall();
  calls.minimized = false;
  await engine.join(chatId, media);
}
/** The group call running in a chat that this account isn't in yet (shows Join). */
export function joinableCall(chatId: string): RunningGroupCall | null {
  const running = calls.running[chatId];
  if (!running || running.joined || callInChat(chatId)) return null;
  return running;
}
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
  const enabling = !call.camera;
  if (enabling) unlockCallAudio();
  await engine?.setCamera(enabling);
  if (enabling && calls.current?.id === call.id && calls.current.phase === "active" && calls.current.camera) connectTone();
}
/** A group call's camera can go on: this device holds a video seat or one is free. */
export function groupCameraAvailable(call: CallView) {
  const g = call.group;
  if (!g) return true;
  if (g.participants.some((p) => p.self && p.video)) return true;
  return g.participants.filter((p) => p.video).length < g.videoSeats;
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
/** The chat list's phone: your call in it, or a group call running in it. */
export function callRunningIn(chatId: string) {
  return callInChat(chatId) || !!calls.running[chatId];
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
  if (s < 60) return t("calls.durationSeconds", { seconds: s });
  if (s < 3600) return s % 60 ? t("calls.durationMinutesSeconds", { minutes: Math.floor(s / 60), seconds: s % 60 }) : t("calls.durationMinutes", { minutes: s / 60 });
  const m = Math.floor((s % 3600) / 60);
  return m ? t("calls.durationHoursMinutes", { hours: Math.floor(s / 3600), minutes: m }) : t("calls.durationHours", { hours: Math.floor(s / 3600) });
}
/**
 * The history line of a call, from its record (core `call_line`, same wording). Every line says
 * whether it was a voice or a video call (owner, 5 Dec 2026): "Voice call · Outgoing · 3 min",
 * "Video call cancelled". With `outgoing`, a finished call also names its direction.
 */
export function callLabel(call: { media: "audio" | "video"; outcome: string; seconds: number; outgoing?: boolean; group?: boolean }) {
  const video = call.media === "video";
  if (call.group) return groupCallLabel(call, video);
  switch (call.outcome) {
    case "started": return video ? t("calls.lineVideoStarted") : t("calls.lineVoiceStarted");
    case "completed": {
      const duration = callDuration(call.seconds);
      if (call.outgoing === undefined) return video ? t("calls.lineVideoCompleted", { duration }) : t("calls.lineVoiceCompleted", { duration });
      if (call.outgoing) return video ? t("calls.lineVideoOutgoing", { duration }) : t("calls.lineVoiceOutgoing", { duration });
      return video ? t("calls.lineVideoIncoming", { duration }) : t("calls.lineVoiceIncoming", { duration });
    }
    case "declined": return video ? t("calls.lineVideoDeclined") : t("calls.lineVoiceDeclined");
    case "cancelled": return video ? t("calls.lineVideoCancelled") : t("calls.lineVoiceCancelled");
    case "busy": return video ? t("calls.lineVideoBusy") : t("calls.lineVoiceBusy");
    case "failed": return video ? t("calls.lineVideoFailed") : t("calls.lineVoiceFailed");
    default: return video ? t("calls.lineVideoMissed") : t("calls.lineVoiceMissed");
  }
}

function groupCallLabel(call: { outcome: string; seconds: number; outgoing?: boolean }, video: boolean) {
  const title = video ? t("calls.groupVideoTitle") : t("calls.groupVoiceTitle");
  const kind = video ? t("calls.groupVideoKind") : t("calls.groupVoiceKind");
  switch (call.outcome) {
    case "started": return t("calls.groupLineStarted", { title });
    case "completed": {
      const duration = callDuration(call.seconds);
      if (call.outgoing === undefined) return t("calls.groupLineCompleted", { title, duration });
      const direction = call.outgoing ? t("calls.outgoing") : t("calls.incoming");
      return t("calls.groupLineDirectional", { title, direction, duration });
    }
    case "declined": return t("calls.groupLineDeclined", { kind });
    case "cancelled": return t("calls.groupLineCancelled", { title });
    case "busy": return t("calls.groupLineBusy", { title });
    case "failed": return t("calls.groupLineFailed", { title });
    default: return t("calls.groupLineMissed", { kind });
  }
}

/** How long "Call ended" shows before the call screen closes (Apple `CallEndedScreen`). */
export const ENDED_SCREEN_MS = 1500;

/**
 * An outgoing call that ended without reaching anyone (declined, busy, failed, missed; a group
 * call nobody joined) stays on screen until you choose: "Leave a message" or Close, like FaceTime
 * (lib/calls/leave-message.ts). Every other ended call clears itself after 1.5 seconds ("Call ended", then closed).
 */
export function keepsEndedScreen(view: CallView | null | undefined): boolean {
  // A call the network kept from connecting stays with its reason on both sides until closed.
  if (keepsReason(view)) return true;
  if (!view || view.direction !== "outgoing" || view.phase !== "ended" || view.startedAt) return false;
  if (view.group) {
    return !view.group.participants.some((p) => !p.self) && (view.ended === "nobody_joined" || view.ended === "failed");
  }
  return view.ended === "declined" || view.ended === "busy" || view.ended === "failed" || view.ended === "missed";
}
