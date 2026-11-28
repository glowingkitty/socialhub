export default {
  step: { index: 3, total: 3 },
  onDone: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "done" })),
};
export const variants = { demo: { step: undefined } };
