const all = { messages: true, groups: true, calls: true, likes: true, comments: true };
const base = { switches: all, mode: "account", onChange: () => {}, error: null };
export default base;
export const variants = {
  someOff: { ...base, switches: { ...all, groups: false, likes: false } },
  demo: { ...base, mode: "demo" },
  failed: { ...base, switches: { ...all, comments: false }, error: "Couldn’t save the notification setting. Try again." },
};
