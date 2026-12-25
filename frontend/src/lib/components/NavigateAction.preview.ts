const place = { name: "xHain Hack & Makespace", address: "Grünberger Straße 16, Berlin", latitude: 52.5132, longitude: 13.4537 };
export default { place, apple: true, round: 60, distance: "2.1 km" };
export const variants = {
  /** Elsewhere there is one maps app: the button is a link. */
  other: { place, apple: false, round: 60, distance: "2.1 km" },
  small: { place, apple: true, round: 44 },
};
