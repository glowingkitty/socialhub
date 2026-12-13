const place = {
  name: "Canal Repair Café",
  category: "cafe",
  street_address: "Musterstraße 12",
  postcode: "10115",
  city: "Berlin",
  latitude: 52.5321,
  longitude: 13.3849,
  osm_id: "node/42",
};

export default { place, apple: false };
export const variants = {
  apple: { place, apple: true },
  legacy: { place: { name: place.name, latitude: place.latitude, longitude: place.longitude }, apple: false },
};
