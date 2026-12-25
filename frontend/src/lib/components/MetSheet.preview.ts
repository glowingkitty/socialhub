const place = { name: "Neighbourhood Garden", date: "2025-06", address: "Prinzessinnenstraße 1", city: "Berlin", category: "garden", source: "nearby" as const };
const say = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default { name: "Lena", value: place, onSave: (saved: unknown) => say(`save:${JSON.stringify(saved)}`), onClose: () => say("close") };
export const variants = { cafe: { value: { ...place, name: "Café Lume", category: "cafe", address: "Reichenberger Straße 80" } }, none: { value: null } };
export const layout = "fill";
