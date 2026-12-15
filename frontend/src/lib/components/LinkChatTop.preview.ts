const base = { side: "owner" as const, name: "Anna", asked: false, onMet: async () => {} };
export default base;
export const variants = {
  asked: { ...base, asked: true },
  accept: { side: "accept" as const, name: "Anna", onMet: async () => {} },
  guest: { side: "guest" as const, onSignup: () => {} },
};
