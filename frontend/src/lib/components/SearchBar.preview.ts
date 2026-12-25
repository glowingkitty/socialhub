const say = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default { label: "Search people", value: "Le", onChange: (value: string) => say(`search:${value}`), onClose: () => say("close"), onDone: () => say("done"), filterId: "people-filters", results: 3 };
export const variants = { empty: { value: "" }, none: { value: "Zzz", results: 0 }, plain: { filterId: undefined } };
export const layout = "fill";
