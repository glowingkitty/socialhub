export default {
  contact: { id: "preview-contact", name: "Alex", phone: "", email: "", notes: "" },
  kind: "background",
  onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: { action: "close" } })),
};
