export default {
  place: { name: "Neighbourhood Garden", date: "2025-06" },
  onEdit: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "met" })),
};
export const variants = {
  noDate: { place: { name: "Neighbourhood Garden" } },
  long: { place: { name: "Gemeinschaftsgarten und Nachbarschaftstreff am alten Güterbahnhof", date: "2024" } },
  readOnly: { onEdit: undefined },
};
