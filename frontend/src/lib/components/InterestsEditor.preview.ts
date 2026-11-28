export default {
  onSaved: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "saved" })),
};
