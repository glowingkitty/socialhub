/**
 * What someone likes, tapped as pictures on Home ("Find people and things to do near you") or chosen
 * in Home's filter menu. Each picture stands for interests of the one catalogue (lib/interests.ts),
 * matched with the same rule as in Events, Spaces and People. Kept sealed in this browser and never
 * sent: the public lists arrive whole and are filtered here.
 */
import { categoryInterests, interestCategories } from "../interests";
import { privatePrefs } from "../secure-store";
import { observable } from "../store";
import { PICTURE_TYPES, pictureOfCategory, type PictureType } from "../type-pictures";

/** The pictures in the order of the board. */
export const TILES: PictureType[] = ["games", "crafts", "outdoors", "music", "food", "tech", "learning", "community"];
/** `topics`: the finer topics chosen instead of the whole picture; `interests` are then exactly these. */
export interface Pick { category: PictureType; interests: string[]; topics?: string[] }

const KEY = "socialhub-home-picks-v1";
export function pickOf(category: PictureType, topics: string[] = []): Pick {
  const interests = interestCategories().filter(({ id }) => pictureOfCategory(id) === category).flatMap(({ id }) => categoryInterests(id));
  return topics.length ? { category, interests: topics, topics } : { category, interests };
}
/** The interests that say the same as their picture. */
const WHOLE = new Set(["crafts", "outdoors", "music", "food", "technology"]);
/** What may stand in the row "Crafts: what exactly?"; the plan keeps those found near the city. */
export const topicChoices = () => TILES.map((category) => ({ category, interests: pickOf(category).interests.filter((id) => !WHOLE.has(id)) }));
/** A picture counts once, or once for each finer topic chosen in it. */
export const pickCount = (picks: Pick[] = homePicks.list) => picks.reduce((sum, { topics }) => sum + (topics?.length || 1), 0);
function load(): Pick[] {
  try {
    const kept = JSON.parse(privatePrefs.get(KEY) ?? "[]") as Pick[];
    return Array.isArray(kept) ? kept.filter((pick) => PICTURE_TYPES.includes(pick?.category) && Array.isArray(pick.interests)) : [];
  } catch {
    return [];
  }
}
export const homePicks = observable({ list: load() });
export type Topics = Partial<Record<PictureType, string[]>>;
export function setPicks(categories: PictureType[], topics: Topics = {}) {
  homePicks.list = TILES.filter((tile) => categories.includes(tile)).map((tile) => pickOf(tile, topics[tile]));
  if (homePicks.list.length) privatePrefs.set(KEY, JSON.stringify(homePicks.list));
  else privatePrefs.remove(KEY);
}
export const pickedInterests = () => new Set(homePicks.list.flatMap((pick) => pick.interests));
