import type { CallView } from "#lib/calls/state";
import { demoCamera, demoScreen } from "#lib/calls/demo-media";

/** An initials avatar on a gradient (original, media-off safe). */
const avatar = `data:image/svg+xml,${encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ae5136"/><stop offset="1" stop-color="#e6a57e"/></linearGradient></defs><rect width="256" height="256" fill="url(#g)"/><text x="128" y="150" font-family="sans-serif" font-size="96" fill="#fff" text-anchor="middle">L</text></svg>')}`;
const NOW = 1_764_400_000_000;
const base: CallView = {
  id: "preview-call", chatId: "preview-chat", personId: "lena", title: "Lena", direction: "outgoing", media: "audio",
  phase: "active", startedAt: NOW - 252_000, muted: false, relayed: false,
  code: { emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"] }, ended: null,
  camera: false, facing: "user", canSwitch: true, screen: false, remoteCamera: false, remoteScreen: false, remoteMuted: false,
  videoAllowed: true, streams: { local: null, camera: null, screen: null },
};
const action = (name: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail: name }));
const props = (call: Partial<CallView>, screenShare: "yes" | "mobile" | "no" = "yes") => ({
  call: { ...base, ...call }, avatar, now: NOW, screenShare,
  onAccept: action("accept"), onDecline: action("decline"), onHangUp: action("hangup"), onToggleMute: action("mute"),
  onToggleCamera: action("camera"), onSwitchCamera: action("flip"), onToggleScreen: action("screen"),
  onMinimize: action("minimize"), onDismiss: action("dismiss"),
});
/** Generated video only when a variant needs it (the canvases animate). */
const video = () => ({ local: demoCamera("You", 2), camera: demoCamera("Lena", 1), screen: null });

export default props({});
export const variants = {
  calling: props({ phase: "calling", startedAt: null, code: null }),
  ringing: props({ phase: "ringing", startedAt: null, code: null }),
  incoming: props({ phase: "incoming", direction: "incoming", startedAt: null, code: null }),
  incomingVideo: props({ phase: "incoming", direction: "incoming", media: "video", startedAt: null, code: null }),
  connecting: props({ phase: "connecting", startedAt: null, code: null }),
  active: props({}),
  muted: props({ muted: true }),
  relayed: props({ relayed: true }),
  guest: props({ videoAllowed: false }),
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
  longName: props({ title: "Maximiliane Alexandra von Hohenberg-Schwarzenfeld" }),
};
