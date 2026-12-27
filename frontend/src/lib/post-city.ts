/**
 * The city a post belongs to in the list ("Posts nearby · Berlin"): never a venue's name.
 * Its position decides, then the city its author chose, then a known city in the label
 * ("xHain, Berlin"). No city found, or only a country: "Around the world".
 */
import { cityNear, type Placed } from "./list-groups";
import { knownCity } from "./places";
import type { PostLocation } from "./types";

export function postPlace(location: PostLocation | null | undefined): Placed | null {
  if (!location || location.precision === "country") return null;
  const parts = location.label.split(",").map((part) => part.trim()).filter(Boolean);
  // The city stands behind the venue: the last known one counts.
  const city = cityNear(location) ?? (location.precision === "city" ? parts[0] : parts.reverse().find((part) => knownCity(part)));
  return city ? { city, point: location } : null;
}
