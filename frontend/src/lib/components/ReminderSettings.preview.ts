const base = { delayMinutes: 2880, support: "push", permission: "default", mode: "account", subscribed: false, onDelay: () => {}, onAllow: () => {} };
export default base;
export const variants = {
  subscribed: { ...base, permission: "granted", subscribed: true },
  off: { ...base, delayMinutes: null },
  ios: { ...base, support: "ios", permission: "unsupported" },
  blocked: { ...base, permission: "denied" },
  demo: { ...base, mode: "demo", permission: "granted" },
};
