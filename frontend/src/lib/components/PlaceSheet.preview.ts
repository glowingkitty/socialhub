const near = [
  { place: { name: "Café Lume", category: "cafe", address: "Reichenberger Straße 80", source: "nearby" as const }, distance: 10 },
  { place: { name: "Neighbourhood Garden", category: "garden", address: "Prinzessinnenstraße 1", source: "nearby" as const }, distance: 120 },
  { place: { name: "Görlitzer Park", category: "park", source: "nearby" as const }, distance: 300 },
];
const say = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default { heading: "Share a place", action: { icon: "send", label: "Share" }, purpose: "chat", locate: "granted", near,
  onDone: (place: { name: string }) => say(`done:${place.name}`), onClose: () => say("close") };
export const variants = { empty: { near: [] }, scan: { ask: true, heading: "Where did you meet?", action: { icon: "check", label: "Save and share" }, skip: "Skip", purpose: "met" } };
export const layout = "fill";
