const onDismiss = () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "dismiss" }));
export default { onDismiss };
export const variants = {};
