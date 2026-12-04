const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
// An event at xHain that starts in 40 minutes (inside the 2 h window), and the space itself.
const soon = new Date(Date.now() + 40 * 60 * 1000);
const xhain = { latitude: 52.5132, longitude: 13.4537 };
const gatherings = [
  { place: { name: "Robotics Night", address: "Grünberger Straße 16, Berlin", ...xhain, source: "nearby" }, gathering: { type: "event", startsAt: soon.toISOString(), endsAt: new Date(soon.getTime() + 2 * 60 * 60 * 1000).toISOString() } },
  { place: { name: "xHain Hack & Makespace", address: "Grünberger Straße 16, Berlin", latitude: 52.5134, longitude: 13.4539, source: "nearby" }, gathering: { type: "space", kind: "Hackerspace" } },
];
export default { value: null, onChange: (place: unknown) => action({ action: "change", place }), fallback: { latitude: 52.52, longitude: 13.405 } };
export const variants = {
  chosen: { value: { name: "xHain Hack & Makespace", city: "Berlin", country: "Germany", latitude: 52.5132, longitude: 13.4537, source: "nearby" } },
  typed: { value: { name: "Drawing circle at the library", source: "typed" } },
  // The post composer's wording ("Where is this post from?"), with "Find places near me".
  post: { purpose: "post", value: { name: "xHain Hack & Makespace", city: "Berlin", country: "Germany", latitude: 52.5132, longitude: 13.4537, source: "nearby" } },
  postEmpty: { purpose: "post" },
  /** Grant geolocation at xHain (52.5132, 13.4537): "Robotics Night · Event · starts in 40 min" comes first. */
  nearbyEvent: { purpose: "post", startLocating: true, gatherings },
};
