const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
// Synthetic example address (not a real person's home).
export const exampleAddress = { label: "Musterstraße 12, 10115 Berlin, Germany", street: "Musterstraße", housenumber: "12", postcode: "10115", city: "Berlin", country: "Germany", latitude: 52.5321, longitude: 13.3849, source: "search" };
export default { value: null, onChange: (address: unknown) => action({ action: "change", address }) };
export const variants = {
  chosen: { value: exampleAddress },
  typed: { value: { label: "Above the bakery on the corner", source: "typed" } },
};
