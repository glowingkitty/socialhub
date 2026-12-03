export default {
  kind: "picture",
  name: "Alex",
  onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: { action: "close" } })),
};
export const variants = { background: { kind: "background" } };
