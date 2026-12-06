const base = { side: "owner" as const, name: "Anna", shared: false, onShare: async () => {}, onShowCode: () => {}, onScan: () => {} };
export default base;
export const variants = {
  shared: { ...base, shared: true },
  guest: { side: "guest" as const, onSignup: () => {} },
};
