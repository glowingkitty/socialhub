/**
 * Floating controls shared by every section (filter, map/list and plus buttons). They
 * live in the app shell and stay mounted across tab switches, so they never flicker;
 * sections only register their filter state and read their map toggle here.
 */
import { observable } from "./store";
import { DEFAULT_SORT, validSort, type ListSection, type ListSort } from "./list-groups";
import type { PostAudienceFilter } from "./circles";

export const FILTER_SECTIONS = ["people", "posts", "events", "spaces", "chats"];
export const MAP_SECTIONS = ["people", "posts", "events", "spaces"];
const PEOPLE_VIEW_KEY = "socialhub-people-view";

function savedPeopleMap() {
  try {
    return typeof localStorage !== "undefined" && localStorage.getItem(PEOPLE_VIEW_KEY) === "map";
  } catch {
    return false;
  }
}

export const floating = observable({
  /** Per section: filters differ from the defaults; the panel is open. */
  filters: {} as Record<string, { active: boolean; open: boolean }>,
  /** Per section: People grid ↔ map, Posts list ↔ map, Events/Spaces map expanded. */
  maps: { people: savedPeopleMap(), posts: false, events: false, spaces: false } as Record<string, boolean>,
  postsGrid: false,
  resultCounts: {} as Partial<Record<string, number>>,
  gatheringGrid: {} as Partial<Record<string, boolean>>,
  /** Per section: the list's sort ("Nearby first" by default), chosen in the filter panel. */
  sorts: {} as Record<string, ListSort>,
});

export function defaultGatheringGrid() {
  return typeof window !== "undefined" && window.matchMedia("(min-width: 900px)").matches;
}

export function sortOf(section: ListSection): ListSort {
  return validSort(section, floating.sorts[section]);
}
export function setSort(section: ListSection, sort: ListSort) {
  if (sort === DEFAULT_SORT) delete floating.sorts[section];
  else floating.sorts[section] = sort;
}

export const filterPanelId = (section: string) => `filter-panel-${section}`;

interface ProfileViews {
  posts: { grid: boolean; map: boolean; query: string; sort: ListSort; audience: PostAudienceFilter };
  events: { grid?: boolean; map: boolean; query: string; sort: ListSort; filter: string };
}

const profileViews = new Map<string, ProfileViews>();

export function profileViewsOf(personId: string): ProfileViews {
  let views = profileViews.get(personId);
  if (!views) {
    views = observable<ProfileViews>({
      posts: { grid: true, map: false, query: "", sort: DEFAULT_SORT, audience: "all" },
      events: { map: false, query: "", sort: DEFAULT_SORT, filter: "all" },
    });
    profileViews.set(personId, views);
  }
  return views;
}

export function resetProfileViews() {
  profileViews.clear();
}

export function setMapView(section: string, on: boolean) {
  floating.maps[section] = on;
  if (section !== "people") return;
  try {
    localStorage.setItem(PEOPLE_VIEW_KEY, on ? "map" : "grid");
  } catch {
    // Private browsing: the choice lasts for this visit only.
  }
}
