const base = { side: "owner" as const, name: "Anna", asked: false, onMet: async () => {} };
export default base;
export const variants = {
  asked: { ...base, asked: true },
  guest: { side: "guest" as const, onSignup: () => {} },
};
