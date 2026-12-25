const base = {
  onClose: () => {},
  onSave: async () => {},
  lookup: async () => [{
    name: "Community Workshop", address: "10 Canal Road", city: "Berlin",
    latitude: 52.51, longitude: 13.45, source: "search",
  }],
};
export default base;
export const variants = {
  editing: { ...base, space: { id: "xhain", title: "xHain Hack & Makespace", description: "A space for curious people to build, repair and learn.", category: "Hack & makespace", rating: "", distance: "",
    address: "Grünberger Straße 16", city: "Berlin", hours: "Mo 19:00-22:00; Fr-Sa 14:00-22:00", image: "", visitors: [], saved: false, x: 0, y: 0, latitude: 52.5132, longitude: 13.4537, interests: ["crafts"], own: true } },
};
