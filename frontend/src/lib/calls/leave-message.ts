/**
 * "Leave a message" when a call isn't answered, like FaceTime (docs/specs/calls.md "Leave a
 * message"; Marco, 12 Dec 2026). On an outgoing call that nobody has answered after 5 seconds
 * (at once when it was declined, busy or couldn't connect) the call screen offers "Leave a voice
 * message" (voice calls) or "Record a video message" (video calls). A group call offers it only
 * while nobody has joined. Tapping it ends the call attempt, opens the chat and hands the call's
 * already open microphone (and camera) over:
 * - voice: the chat's recorder starts at once (pause, resume, cancel, send; voice-session.ts), and
 *   the message goes out as a normal end-to-end encrypted voice message with its transcript;
 * - video: the chat camera opens in Video mode on the front camera and starts recording (at most
 *   60 seconds); stopping shows the media preview, Send sends it as an encrypted video.
 * A call that already ended has no open microphone or camera: the recorder asks the browser again.
 * Apple counterpart: SocialHubKit `LeaveMessage` and the app's call screen.
 */
import { openPanel } from "#lib/panels";
import { observable } from "#lib/store";
import { startRecording } from "#lib/voice-session";
import { callEngine, calls, dismissCall, hangUp, type CallEnd, type CallView } from "./state";

/** How long an outgoing call rings before the button shows. */
export const LEAVE_MESSAGE_AFTER_MS = 5000;
/** The longest video message. */
export const VIDEO_MESSAGE_SECONDS = 60;
/** Ends that mean the other side was never reached: the button shows at once. */
const UNREACHED: ReadonlySet<CallEnd> = new Set<CallEnd>(["declined", "busy", "failed", "missed", "nobody_joined", "network_server", "network_peer"]);

export type LeaveMessageKind = "voice" | "video";

/** When each outgoing call started dialling (this page), and group calls someone joined. */
const dialled = new Map<string, number>();
const joined = new Set<string>();

/**
 * The button the call screen shows now, or null. `now` is the screen's clock (ms).
 */
export function leaveMessageOffer(call: CallView, now: number): LeaveMessageKind | null {
  if (call.direction !== "outgoing" || call.phase === "incoming") return null;
  const kind: LeaveMessageKind = call.media === "video" ? "video" : "voice";
  if (!dialled.has(call.id)) dialled.set(call.id, now);
  const waited = now - (dialled.get(call.id) ?? now) >= LEAVE_MESSAGE_AFTER_MS;
  if (call.group) {
    if (call.group.participants.some((p) => !p.self)) joined.add(call.id);
    if (joined.has(call.id)) return null;
    if (call.phase === "ended") return call.ended === "nobody_joined" || call.ended === "failed" ? kind : null;
    return waited ? kind : null;
  }
  // Answered once: a normal call that ended.
  if (call.startedAt) return null;
  if (call.phase === "ended") return call.ended && UNREACHED.has(call.ended) ? kind : null;
  if (call.phase === "calling" || call.phase === "ringing") return waited ? kind : null;
  return null;
}

/** A video message waiting for its chat's composer to open the camera (MessageComposer). */
export const videoMessage = observable({
  pending: null as { chatId: string; stream: MediaStream | null } | null,
});

/** The composer of `chatId` takes the waiting video message (once). */
export function takeVideoMessage(chatId: string) {
  const pending = videoMessage.pending;
  if (!pending || pending.chatId !== chatId) return null;
  videoMessage.pending = null;
  return pending;
}

/** The button: end the call attempt and record the message in the chat. */
export async function leaveMessage(call: CallView, signup?: () => void) {
  const kind: LeaveMessageKind = call.media === "video" ? "video" : "voice";
  const engine = callEngine();
  let stream: MediaStream | null = null;
  if (calls.current?.id === call.id && call.phase !== "ended") {
    if (!signup && !call.group && engine?.leaveMessage) stream = await engine.leaveMessage();
    else await hangUp();
  }
  dialled.delete(call.id);
  joined.delete(call.id);
  dismissCall();
  if (calls.current?.id === call.id) calls.current = null;
  openPanel({ kind: "chat", id: call.chatId });
  if (signup) { signup(); return; }
  if (kind === "voice") {
    for (const track of stream?.getVideoTracks() ?? []) track.stop();
    await startRecording(call.chatId, call.title, stream);
  } else {
    videoMessage.pending = { chatId: call.chatId, stream };
  }
}
