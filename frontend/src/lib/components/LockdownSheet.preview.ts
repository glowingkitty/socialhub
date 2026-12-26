const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));

export default { mode: "on", onConfirm: (places: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `confirm:${places}` })), onClose: fire("close") };
export const variants = {
  /** From Settings > Privacy: asks about saved meeting places next. */
  settings: { askPlaces: true },
  off: { mode: "off" },
  busy: { busy: true },
};
