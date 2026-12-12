import type { CallView } from "#lib/calls/state";
import { demoCamera, demoScreen } from "#lib/calls/demo-media";
import { transcribeIdle, transcribeStep, type Transcribe, type TranscribeEvent } from "#lib/calls/transcribe";

/** An initials avatar on a gradient (original, media-off safe). */
const avatar = `data:image/svg+xml,${encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ae5136"/><stop offset="1" stop-color="#e6a57e"/></linearGradient></defs><rect width="256" height="256" fill="url(#g)"/><text x="128" y="150" font-family="sans-serif" font-size="96" fill="#fff" text-anchor="middle">L</text></svg>')}`;
const NOW = 1_764_400_000_000;
const base: CallView = {
  id: "preview-call", chatId: "preview-chat", personId: "lena", title: "Lena", direction: "outgoing", media: "audio",
  phase: "active", startedAt: NOW - 252_000, muted: false, relayed: false,
  code: { emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"] }, ended: null,
  camera: false, facing: "user", canSwitch: true, screen: false, remoteCamera: false, remoteScreen: false, remoteMuted: false,
  videoAllowed: true, streams: { local: null, camera: null, screen: null }, postQuantum: true,
  me: "me", canTranscribe: false, transcribe: transcribeIdle(["me", "lena"]),
};
/** Call transcription (transcribe.ts) after these events, as this browser ("me") sees them. */
const after = (...events: TranscribeEvent[]): Transcribe =>
  events.reduce((t, e) => transcribeStep(t, e, "me").state, transcribeIdle(["me", "lena"]));
/** Lena's app has Apple Intelligence (level 4); this browser can't transcribe (level 0). */
const lenaCan: TranscribeEvent[] = [{ type: "cap", by: "lena", level: 4, power: 2 }, { type: "cap", by: "me", level: 0, power: 1 }];
/** This device (the app on a Mac) is the best one; Lena's phone has no speech model yet. */
const meCan: TranscribeEvent[] = [{ type: "cap", by: "me", level: 4, power: 2 }, { type: "cap", by: "lena", level: 0, power: 0 }];
const asked = after(...lenaCan, { type: "request", by: "lena", section: "s1" });
const live = after(...lenaCan, { type: "request", by: "lena", section: "s1" }, { type: "allow", by: "me", section: "s1" });
/** A browser on a computer transcribes roughly when no app in the call can (level 1). */
const rough = after({ type: "cap", by: "me", level: 1, power: 2 }, { type: "cap", by: "lena", level: 0, power: 1 }, { type: "request", by: "lena", section: "s1" }, { type: "allow", by: "me", section: "s1" });
const action = (name: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail: name }));
const props = (call: Partial<CallView>, screenShare: "yes" | "mobile" | "no" = "yes") => ({
  call: { ...base, ...call }, avatar, now: NOW, screenShare,
  onAccept: action("accept"), onDecline: action("decline"), onHangUp: action("hangup"), onToggleMute: action("mute"),
  onToggleCamera: action("camera"), onSwitchCamera: action("flip"), onToggleScreen: action("screen"),
  onMinimize: action("minimize"), onDismiss: action("dismiss"), onTranscribe: (a: string) => action(`transcribe-${a}`)(),
  onLeaveMessage: action("leave-message"), leaveMessage: null as "voice" | "video" | null,
});
/** Generated video only when a variant needs it (the canvases animate). */
const video = () => ({ local: demoCamera("You", 2), camera: demoCamera("Lena", 1), screen: null });

export default props({});
export const variants = {
  calling: props({ phase: "calling", startedAt: null, code: null }),
  ringing: props({ phase: "ringing", startedAt: null, code: null }),
  /** "Leave a message" (leave-message.ts): unanswered after 5 seconds, declined, a busy video call. */
  leaveVoice: { ...props({ phase: "ringing", startedAt: null, code: null }), leaveMessage: "voice" as const },
  leaveDeclined: { ...props({ phase: "ended", ended: "declined", startedAt: null, code: null }), leaveMessage: "voice" as const },
  leaveVideo: { ...props({ phase: "ended", ended: "busy", media: "video", startedAt: null, code: null }), leaveMessage: "video" as const },
  incoming: props({ phase: "incoming", direction: "incoming", startedAt: null, code: null }),
  incomingVideo: props({ phase: "incoming", direction: "incoming", media: "video", startedAt: null, code: null }),
  /** A chat still on the classical suite (no real call can start there; label fallback). */
  classical: props({ postQuantum: false }),
  incomingClassical: props({ phase: "incoming", direction: "incoming", startedAt: null, code: null, postQuantum: false }),
  connecting: props({ phase: "connecting", startedAt: null, code: null }),
  active: props({}),
  muted: props({ muted: true }),
  relayed: props({ relayed: true }),
  mobile: props({}, "mobile"),
  get video() { return props({ media: "video", camera: true, remoteCamera: true, streams: video() }); },
  get videoCameraOff() { return props({ media: "video", camera: false, remoteCamera: true, streams: { ...video(), local: null } }); },
  get sharing() { return props({ media: "video", camera: true, screen: true, remoteCamera: true, streams: video() }); },
  get remoteScreen() {
    return props({ media: "video", remoteCamera: true, remoteScreen: true, streams: { local: null, camera: demoCamera("Lena", 1), screen: demoScreen("Lena’s weekend plan") } });
  },
  ended: props({ phase: "ended", ended: "completed" }),
  declined: props({ phase: "ended", ended: "declined", code: null, startedAt: null }),
  unsupported: props({ phase: "ended", ended: "unsupported", code: null, startedAt: null }),
  /** The network kept an answered call from connecting (engine.ts CONNECT_SECONDS): the reason, kept until closed. */
  networkPeer: props({ phase: "ended", ended: "network_peer", code: null, startedAt: null }),
  networkServer: props({ phase: "ended", ended: "network_server", direction: "incoming", code: null, startedAt: null }),
  longName: props({ title: "Maximiliane Alexandra von Hohenberg-Schwarzenfeld" }),
  /** Call transcription: Lena's app asks; it runs (the glow for everyone); stopped; declined. */
  transcribeAsked: props({ transcribe: asked }),
  transcribeActive: props({ transcribe: live }),
  transcribeStopped: props({ transcribe: transcribeStep(live, { type: "stop", by: "me", section: "s1" }, "me").state }),
  transcribeDeclined: props({ transcribe: transcribeStep(asked, { type: "decline", by: "me", section: "s1" }, "me").state }),
  /** The app (it can transcribe): waiting for Lena to allow, then transcribing on this device. */
  transcribeAsking: props({ canTranscribe: true, transcribe: after(...meCan, { type: "request", by: "me", section: "s1" }) }),
  transcribeOwn: props({ canTranscribe: true, transcribe: after(...meCan, { type: "request", by: "me", section: "s1" }, { type: "allow", by: "lena", section: "s1" }) }),
  /** This browser on a computer transcribes roughly; the summary comes later from an app. */
  transcribeRough: props({ canTranscribe: true, transcribe: rough }),
  /** Lena's app can transcribe, so this browser may turn it on too. */
  transcribeCanAsk: props({ canTranscribe: true, transcribe: after(...lenaCan) }),
  get transcribeVideo() { return props({ media: "video", camera: true, remoteCamera: true, streams: video(), transcribe: live }); },

};
