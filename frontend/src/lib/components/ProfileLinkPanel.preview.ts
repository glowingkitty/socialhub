const base = { name: "Marco", avatar: "", stage: "ready" as const, error: "", onStart: () => {}, onClose: () => {} };
export default base;
export const variants = {
  starting: { ...base, initialName: "Anna", stage: "starting" as const },
  unavailable: { ...base, stage: "error" as const, error: "This link doesn’t work anymore. Ask them for their current profile link." },
};
