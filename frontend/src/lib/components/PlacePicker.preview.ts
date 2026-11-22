const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default { value: null, onChange: (place: unknown) => action({ action: "change", place }), fallback: { latitude: 52.52, longitude: 13.405 } };
export const variants = {
  chosen: { value: { name: "xHain Hack & Makespace", city: "Berlin", country: "Germany", latitude: 52.5132, longitude: 13.4537, source: "nearby" } },
  typed: { value: { name: "Drawing circle at the library", source: "typed" } },
};
