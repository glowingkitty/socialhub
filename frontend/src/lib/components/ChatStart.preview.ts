const base = {
  name: "Christopher Lang", avatar: "", profileHref: "#people",
  meeting: { name: "Chaos Computer Club Berlin", city: "Berlin", date: "2026-12-10", latitude: 52.5222, longitude: 13.3857 },
  metOpening: { label: "Open space page", onOpen: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "open" })) },
  onEditMeeting: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "met" })),
  encryption: { postQuantum: true },
  settings: { disappearing: 0, muted: false, onOpen: () => {} },
};

export default base;
export const variants = { timer: { settings: { disappearing: 3600, muted: true, onOpen: () => {} } }, noMeeting: { meeting: null } };
