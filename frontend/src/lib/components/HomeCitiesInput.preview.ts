const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default { value: ["Berlin, Germany"], onChange: (cities: unknown) => action({ action: "change", cities }) };
export const variants = { empty: { value: [] }, two: { value: ["Berlin, Germany", "Lisbon, Portugal"] } };
