export default {
  "aria-label": "Add contact",
  children: "Scan a QR code or add a contact manually.",
  onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" })),
};
