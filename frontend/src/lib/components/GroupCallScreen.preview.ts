import type { CallParticipant, CallView, GroupCallState } from "#lib/calls/state";
import { demoCamera } from "#lib/calls/demo-media";

/** Initials avatars on gradients (original, media-off safe). */
const face = (letter: string, a: string, b: string) =>
  `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs><rect width="256" height="256" fill="url(#g)"/><text x="128" y="150" font-family="sans-serif" font-size="96" fill="#fff" text-anchor="middle">${letter}</text></svg>`)}`;
const FACES: Record<string, string> = {
  me: face("Y", "#6b5ca5", "#d9cdf2"), lena: face("L", "#ae5136", "#e6a57e"), sam: face("S", "#167b80", "#9fd3cf"),
  mira: face("M", "#3f7d4e", "#b9dcbf"), jon: face("J", "#8a5a12", "#e8c98f"), ada: face("A", "#7a2e55", "#e9b4cf"),
};
const NOW = 1_764_400_000_000;
const person = (id: string, name: string, extra: Partial<CallParticipant> = {}): CallParticipant => ({
  id: `${id}:p`, personId: id, name, video: false, camera: false, muted: false, state: "connected", stream: null, ...extra,
});
const me = (extra: Partial<CallParticipant> = {}) => person("me", "You", { self: true, ...extra });
const group = (participants: CallParticipant[], extra: Partial<GroupCallState> = {}): GroupCallState => ({
  participants, videoSeats: 3, maxParticipants: 6, starterId: "lena", starterName: "Lena", videoFull: false, transport: "mesh", ...extra,
});
const base: CallView = {
  id: "preview-group-call", chatId: "preview-group", personId: "lena", title: "Climbing crew", direction: "outgoing", media: "audio",
  phase: "active", startedAt: NOW - 252_000, muted: false, relayed: false,
  code: { emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"] }, ended: null,
  camera: false, facing: "user", canSwitch: true, screen: false, remoteCamera: false, remoteScreen: false, remoteMuted: false,
  videoAllowed: true, streams: { local: null, camera: null, screen: null }, postQuantum: true,
  group: group([me(), person("lena", "Lena"), person("sam", "Sam", { muted: true }), person("mira", "Mira", { speaking: true })]),
};
const action = (name: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail: name }));
const props = (call: Partial<CallView>) => ({
  call: { ...base, ...call }, groupAvatar: face("C", "#2c5d8a", "#a9c9e6"), avatarOf: (id: string) => FACES[id] ?? FACES.lena, now: NOW,
  onAccept: action("accept"), onDecline: action("decline"), onHangUp: action("hangup"), onToggleMute: action("mute"),
  onToggleCamera: action("camera"), onSwitchCamera: action("flip"), onMinimize: action("minimize"), onDismiss: action("dismiss"),
});
/** Generated camera canvases only when a variant needs them (they animate). */
const video = () => group([
  me({ video: true, camera: true, stream: demoCamera("You", 2) }),
  person("lena", "Lena", { video: true, camera: true, stream: demoCamera("Lena", 1), speaking: true }),
  person("sam", "Sam", { video: true, camera: true, stream: demoCamera("Sam", 0) }),
  person("mira", "Mira", { muted: true }),
  person("jon", "Jon"),
]);

export default props({});
export const variants = {
  incoming: props({ phase: "incoming", direction: "incoming", startedAt: null, code: null, group: group([person("lena", "Lena"), person("sam", "Sam")]) }),
  incomingVideo: props({ phase: "incoming", direction: "incoming", media: "video", startedAt: null, code: null, group: group([person("lena", "Lena", { video: true })]) }),
  /** A video call whose three video seats are taken: join with audio. */
  incomingVideoFull: props({
    phase: "incoming", direction: "incoming", media: "video", startedAt: null, code: null,
    group: group([person("lena", "Lena", { video: true }), person("sam", "Sam", { video: true }), person("mira", "Mira", { video: true })], { videoFull: true }),
  }),
  /** A group still on the classical suite: the call says "End-to-end encrypted". */
  incomingClassical: props({ phase: "incoming", direction: "incoming", startedAt: null, code: null, postQuantum: false, group: group([person("lena", "Lena")]) }),
  ringing: props({ phase: "calling", startedAt: null, code: null, group: group([me()]) }),
  joining: props({ phase: "connecting", direction: "incoming", startedAt: null, code: null, group: group([me(), person("lena", "Lena", { state: "connecting" })]) }),
  two: props({ group: group([me(), person("lena", "Lena")]) }),
  active: props({}),
  six: props({ group: group([me(), person("lena", "Lena"), person("sam", "Sam"), person("mira", "Mira", { muted: true }), person("jon", "Jon", { state: "reconnecting" }), person("ada", "Ada")]) }),
  muted: props({ muted: true, group: group([me({ muted: true }), person("lena", "Lena"), person("sam", "Sam")]) }),
  relayed: props({ relayed: true }),
  classical: props({ postQuantum: false }),
  get video() { return props({ media: "video", camera: true, group: video() }); },
  /** In a video call with audio only (the three video seats are taken). */
  audioOnly: props({ media: "video", group: group([me(), person("lena", "Lena", { video: true }), person("sam", "Sam", { video: true }), person("mira", "Mira", { video: true })]) }),
  ended: props({ phase: "ended", ended: "completed" }),
  full: props({ phase: "ended", ended: "call_full", code: null, startedAt: null }),
  longName: props({ title: "Saturday morning climbing crew and friends from the gym" }),
};
