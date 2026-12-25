const onChange = (selected: string[]) => document.dispatchEvent(new CustomEvent("preview-action", { detail: selected.join() }));

export default {
  label: "Show",
  choices: [
    { id: "nearby", label: "Nearby", icon: "navigation" }, { id: "close", label: "Close friends", icon: "heart" }, { id: "met", label: "Met", icon: "users" },
    { id: "following", label: "Following", icon: "bell" }, { id: "discover", label: "Discover", icon: "compass" },
  ],
  selected: ["nearby"],
  single: true,
  onChange,
};
export const variants = {
  interests: {
    label: "Interests", single: false, selected: ["climbing", "cycling"],
    choices: [
      { id: "climbing", label: "Climbing", icon: "mountain" }, { id: "cycling", label: "Cycling", icon: "bike" }, { id: "hiking", label: "Hiking", icon: "footprints" },
      { id: "camping", label: "Camping", icon: "tent" }, { id: "photography", label: "Photography", icon: "camera" }, { id: "gardening", label: "Gardening", icon: "sprout" },
    ],
  },
  plain: { choices: [{ id: "nearby", label: "Nearby" }, { id: "met", label: "Met" }] },
};
