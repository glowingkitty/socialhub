/** The refined design draws an icon in front of every tag. Icons follow the boards; the rest take their category's. */
import type { LucideName } from "#lib/design/generated/lucide";
import { curatedEntry } from "#lib/interests";

const CATEGORY: Record<string, LucideName> = {
  sports: "dumbbell", fitness: "dumbbell", outdoors: "trees", creative: "palette", crafts: "scissors", music: "music", tech: "cpu", games: "dices",
  food: "utensils", learning: "book-open", culture: "landmark", causes: "heart-handshake", community: "users", lifestyle: "sun", family: "house",
};
const INTEREST: Record<string, LucideName> = {
  climbing: "mountain", mountaineering: "mountain", hiking: "footprints", walking: "footprints", running: "footprints", camping: "tent", cycling: "bike",
  mountain_biking: "bike", indoor_cycling: "bike", cycling_advocacy: "bike", swimming: "waves", wild_swimming: "waves", surfing: "waves",
  gardening: "sprout", urban_gardening: "sprout", community_gardens: "sprout", houseplants: "leaf", photography: "camera", film_photography: "camera",
  ceramics: "shapes", design: "pen-tool", graphic_design: "pen-tool", ux_design: "pen-tool", making: "hammer", woodworking: "hammer", repair: "wrench",
  reading: "book-open", libraries: "library", cooking: "chef-hat", baking: "croissant", bread_baking: "croissant", coffee: "coffee", craft_beer: "beer",
  languages: "languages", travel: "plane", filmmaking: "video", privacy: "lock", mechanical_keyboards: "keyboard", public_transport: "train-front",
};

export function interestIcon(key: string): LucideName {
  return INTEREST[key] ?? CATEGORY[curatedEntry(key)?.category ?? ""] ?? "tag";
}
