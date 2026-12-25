const onClose = () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" }));
export default { onClose };
export const variants = { guest: { onClose, canSearch: false } };
export const layout = "fill";
