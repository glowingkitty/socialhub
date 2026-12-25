export default {
  place: { name: "Neighbourhood Garden", date: "2025-06" },
  opening: { label: "Open space page", onOpen: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "open" })) },
  onEdit: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "met" })),
};
export const variants = {
  noDate: { place: { name: "Neighbourhood Garden" } },
  long: { place: { name: "Gemeinschaftsgarten und Nachbarschaftstreff am alten Güterbahnhof", date: "2024" } },
  map: { opening: { label: "Open Neighbourhood Garden in Maps", href: "https://maps.example/?q=garden" } },
  readOnly: { opening: undefined, onEdit: undefined },
};
