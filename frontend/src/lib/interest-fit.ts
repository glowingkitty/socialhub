/**
 * Which interests fit together (docs/ui/refined, `PhFiltPeople2`): once one is chosen, the filter's
 * line shows the chosen ones first, then what goes with them, and leaves out the rest (all of them
 * stay in the full list). A fixed list in the app: nothing about anyone's choices is used or kept.
 */
import { curatedEntry } from "./interests";

/** The interests the list was made for; every other one follows the closest of them. */
const ANCHORS = ["climbing", "hiking", "camping", "cycling", "swimming", "gym", "outdoors", "photography", "art", "ceramics", "design", "making",
  "board_games", "reading", "cooking", "baking", "gardening", "music"];
/** FIT[a][b]: how well b goes with a, 0 (not at all) to 8. */
const FIT = [
  [0, 8, 6, 4, 3, 7, 5, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], [6, 0, 7, 5, 3, 0, 8, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [6, 8, 0, 5, 3, 0, 7, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0], [4, 8, 5, 0, 3, 7, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [4, 5, 0, 7, 0, 8, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0], [8, 5, 0, 6, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [4, 8, 7, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 6, 0], [0, 5, 0, 0, 0, 0, 7, 0, 8, 0, 6, 0, 0, 0, 0, 0, 0, 4],
  [0, 0, 0, 0, 0, 0, 0, 6, 0, 7, 8, 5, 0, 3, 0, 0, 0, 4], [0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 6, 7, 0, 0, 0, 5, 0, 0],
  [0, 0, 0, 0, 0, 0, 0, 7, 8, 5, 0, 6, 0, 4, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0, 0, 0, 6, 7, 8, 0, 0, 0, 0, 0, 5, 4],
  [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 8, 7, 0, 0, 6], [0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 8, 0, 5, 0, 0, 6],
  [0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 5, 0, 8, 7, 0], [0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 5, 0, 8, 0, 6, 0],
  [0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 5, 0, 0, 7, 6, 0, 0], [0, 0, 0, 0, 0, 0, 0, 7, 8, 0, 0, 0, 5, 6, 0, 0, 0, 0],
];
/** Two interests of one kind that aren't on the list themselves (bouldering and climbing are). */
const SAME_KIND = 9;
/** Where an interest off the list belongs. Kinds without a match here only go with their own. */
const NEAREST: Record<string, string> = {
  mountaineering: "climbing", via_ferrata: "climbing", caving: "climbing", backpacking: "hiking", walking: "hiking", nordic_walking: "hiking", bushcraft: "camping",
  mountain_biking: "cycling", indoor_cycling: "cycling", triathlon: "cycling", wild_swimming: "swimming", scuba_diving: "swimming", snorkelling: "swimming", surfing: "swimming",
  urban_gardening: "gardening", community_gardens: "gardening", houseplants: "gardening", film_photography: "photography", filmmaking: "photography",
  graphic_design: "design", ux_design: "design", interior_design: "design", illustration: "art", bread_baking: "baking", libraries: "reading",
};
const KIND: Record<string, string> = {
  sports: "gym", fitness: "gym", outdoors: "outdoors", creative: "art", crafts: "making", music: "music", games: "board_games", food: "cooking",
};

function anchorOf(key: string): string {
  if (ANCHORS.includes(key)) return key;
  const category = curatedEntry(key)?.category ?? key;
  return NEAREST[key] ?? KIND[category] ?? category;
}

/** How well `other` goes with `chosen`; 0 = not related. */
export function interestFit(chosen: string, other: string): number {
  const a = anchorOf(chosen);
  const b = anchorOf(other);
  if (a === b) return SAME_KIND;
  return FIT[ANCHORS.indexOf(a)]?.[ANCHORS.indexOf(b)] ?? 0;
}

/** Chosen first (in the order chosen), then the fitting ones, best first. Nothing chosen: all as given. */
export function fittingInterests(options: string[], chosen: string[]): string[] {
  if (!chosen.length) return options;
  const rest = options.filter((key) => !chosen.includes(key))
    .map((key, index) => ({ key, index, score: chosen.reduce((sum, one) => sum + interestFit(one, key), 0) }))
    .filter(({ score }) => score > 0)
    .sort((a, b) => b.score - a.score || a.index - b.index);
  return [...chosen, ...rest.map(({ key }) => key)];
}
