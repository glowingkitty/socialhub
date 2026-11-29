import type { CallView } from "#lib/calls/state";

/** An initials avatar on a gradient (original, media-off safe). */
const avatar = `data:image/svg+xml,${encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ae5136"/><stop offset="1" stop-color="#e6a57e"/></linearGradient></defs><rect width="256" height="256" fill="url(#g)"/><text x="128" y="150" font-family="sans-serif" font-size="96" fill="#fff" text-anchor="middle">L</text></svg>')}`;
const NOW = 1_764_400_000_000;
const base: CallView = {
  id: "preview-call", chatId: "preview-chat", personId: "lena", title: "Lena", direction: "outgoing", media: "audio",
  phase: "active", startedAt: NOW - 252_000, muted: false, relayed: false,
  code: { emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"] }, ended: null,
};
const action = (name: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail: name }));
const props = (call: Partial<CallView>, minimized = false) => ({
  call: { ...base, ...call }, minimized, avatar, now: NOW,
  onAccept: action("accept"), onDecline: action("decline"), onHangUp: action("hangup"), onToggleMute: action("mute"),
  onMinimize: action("minimize"), onRestore: action("restore"), onDismiss: action("dismiss"),
});

export default props({});
export const variants = {
  calling: props({ phase: "calling", startedAt: null, code: null }),
  ringing: props({ phase: "ringing", startedAt: null, code: null }),
  incoming: props({ phase: "incoming", direction: "incoming", startedAt: null, code: null }),
  connecting: props({ phase: "connecting", startedAt: null, code: null }),
  active: props({}),
  muted: props({ muted: true }),
  relayed: props({ relayed: true }),
  ended: props({ phase: "ended", ended: "completed" }),
  declined: props({ phase: "ended", ended: "declined", code: null, startedAt: null }),
  unsupported: props({ phase: "ended", ended: "unsupported", code: null, startedAt: null }),
  minimized: props({}, true),
  minimizedMuted: props({ muted: true }, true),
  longName: props({ title: "Maximiliane Alexandra von Hohenberg-Schwarzenfeld" }),
};
