export default {
  onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "cancel" })),
  onRecorded: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "recorded" })),
};
