const mine = ["climbing", "design", "custom:sourdough baking"];
export default {
  items: [
    { key: "design", private: false }, { key: "art", private: false }, { key: "coffee", private: false },
    { key: "climbing", private: true }, { key: "custom:Sourdough baking", private: true },
  ],
  mine,
};
export const variants = {
  own: { own: true },
  nothingShared: { mine: [] },
};
