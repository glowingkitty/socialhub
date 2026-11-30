export default {
  step: { index: 4, total: 4 },
  onDone: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "done" })),
};
export const variants = { demo: { step: undefined } };
