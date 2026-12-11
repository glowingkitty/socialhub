const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default { onChoose: () => action("choose"), onClose: () => action("close") };
