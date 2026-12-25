import type { SpaceItem } from "./types";

/** The space's stars, when it has ratings ("4.8 · 213 ratings"); real spaces only count saves ("3 saved"). */
export const starsOf = (space: Pick<SpaceItem, "rating">) => /^\d[.,]\d(?=\s*(?:·|$))/.exec(space.rating)?.[0];

/** "2.1 km" from "2.1 km away"; nothing when only the city is known. */
export const distanceOf = (space: Pick<SpaceItem, "distance"> | undefined) => /^\d[\d.,]*\s?k?m\b/.exec(space?.distance ?? "")?.[0];
