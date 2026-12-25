/**
 * A place without a photo shows a coloured piece of map with an icon for its kind (docs/ui/refined,
 * `PlaceKinds`). Our own drawing, no media files. Apple draws the same.
 */
import type { LucideName } from "./design/generated/lucide";

/** `ground`, `road`, `block`: the piece of map. The icon stands on a light disc in the block colour. */
export const PLACE_PICTURES = {
  cafe: { ground: "#8d4b26", road: "#a7633a", block: "#6d3518", icon: "coffee" },
  park: { ground: "#2f7048", road: "#43895d", block: "#1f5334", icon: "trees" },
  bar: { ground: "#6c3b80", road: "#855198", block: "#4f2760", icon: "beer" },
  library: { ground: "#2f5a90", road: "#4672aa", block: "#1f406b", icon: "library" },
  food: { ground: "#9c3f34", road: "#b7574a", block: "#742a22", icon: "utensils" },
  shop: { ground: "#80651f", road: "#9b7e34", block: "#5e4912", icon: "shopping-bag" },
  museum: { ground: "#42607e", road: "#5a7997", block: "#2c455e", icon: "landmark" },
  station: { ground: "#24707a", road: "#3a8993", block: "#155058", icon: "train-front" },
  point: { ground: "#5a4a40", road: "#756357", block: "#3f332b", icon: "map-pin" },
} as const satisfies Record<string, { ground: string; road: string; block: string; icon: LucideName }>;
export type PlacePicture = keyof typeof PLACE_PICTURES;

/** OpenStreetMap's own values, as places.ts passes them on (underscores already spaces). */
const PLACE_VALUES: Record<Exclude<PlacePicture, "point">, string[]> = {
  cafe: ["cafe", "coffee", "coffee shop", "ice cream", "bakery"],
  park: ["park", "garden", "nature reserve", "playground", "wood", "forest", "beach", "viewpoint", "recreation ground"],
  bar: ["bar", "pub", "biergarten", "nightclub"],
  library: ["library", "books", "public bookcase"],
  food: ["restaurant", "fast food", "food court"],
  shop: ["shop", "supermarket", "mall", "department store", "marketplace", "convenience", "clothes", "kiosk"],
  museum: ["museum", "gallery", "arts centre", "theatre", "cinema", "attraction", "monument", "memorial", "castle", "townhall"],
  station: ["station", "halt", "tram stop", "bus stop", "bus station", "stop", "platform", "subway entrance", "ferry terminal", "aerodrome"],
};
const PLACE_BY_VALUE = new Map(Object.entries(PLACE_VALUES).flatMap(([kind, values]) => values.map((value) => [value, kind as PlacePicture] as const)));

/** The picture for a place's OpenStreetMap kind; an unknown one is a point on the map. */
export function placePicture(kind: string | undefined): PlacePicture {
  return PLACE_BY_VALUE.get(kind?.trim().toLocaleLowerCase("en").replace(/_/g, " ") ?? "") ?? "point";
}
