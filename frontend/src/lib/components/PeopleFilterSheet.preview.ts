import { emptyPeopleFilters } from "#lib/people-filters";
const interests = ["climbing", "hiking", "camping", "cycling", "swimming", "gym", "outdoors", "photography", "art", "ceramics", "design", "making", "board_games", "reading", "cooking", "baking", "gardening", "music"];
export default {
  filters: { ...emptyPeopleFilters, interests: ["climbing"], distance: 25, minAge: 25, maxAge: 45, languages: ["English", "German"] },
  profile: { city: "Berlin", birthYear: 1990, gender: { kind: "woman" }, languages: ["English"] },
  languages: ["English", "German", "Spanish"], interests, mine: new Set(["climbing", "art"]), count: 24,
  onChange: (filters: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail: JSON.stringify(filters) })),
};
export const variants = {
  two: { filters: { ...emptyPeopleFilters, interests: ["climbing", "art"] } },
  empty: { filters: emptyPeopleFilters, count: 1 },
  needs: { filters: emptyPeopleFilters, profile: {}, mine: new Set() },
};
export const layout = "fill";
