const base = { delayMinutes: 2880, support: "push", permission: "default", mode: "account", subscribed: false, onDelay: () => {}, onAllow: () => {}, test: { state: "idle" }, onTest: () => {} };
export default base;
export const variants = {
  subscribed: { ...base, permission: "granted", subscribed: true },
  off: { ...base, delayMinutes: null },
  ios: { ...base, support: "ios", permission: "unsupported" },
  blocked: { ...base, permission: "denied" },
  demo: { ...base, mode: "demo", permission: "granted" },
  sending: { ...base, permission: "granted", subscribed: true, test: { state: "sending" } },
  tested: {
    ...base,
    permission: "granted",
    subscribed: true,
    test: {
      state: "done",
      lines: [
        { label: "This browser", status: "Sent. It should appear in a few seconds.", ok: true },
        { label: "iPhone or iPad", status: "Sent. It should appear in a few seconds.", ok: true },
        { label: "Mac", status: "Not sent: this device’s registration was out of date and was removed. Open SocialHub on it to register again.", ok: false },
      ],
    },
  },
  unconfigured: {
    ...base,
    permission: "granted",
    subscribed: true,
    test: {
      state: "done",
      lines: [{ label: "iPhone or iPad", status: "Not sent: Apple notifications aren’t set up on the server yet.", ok: false }],
      note: "Apple devices are registered, but the server can’t reach them yet.",
    },
  },
  testFailed: { ...base, permission: "granted", test: { state: "error", message: "Too many tests. Try again in a minute." } },
};
