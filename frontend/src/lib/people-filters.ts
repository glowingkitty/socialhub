import { t } from "#lib/i18n";
import { distanceMetres, knownCity } from "#lib/places";
import { fold } from "#lib/interests";
import type { CircleFilter } from "#lib/circles";

export type Gender = "woman" | "man" | "nonBinary" | "selfDescribe" | "preferNotToSay";
export const genders = ["woman", "man", "nonBinary", "selfDescribe", "preferNotToSay"] as const;

const genderKeys = {
  woman: "people.setupWoman", man: "people.setupMan", nonBinary: "people.setupNonBinary",
  selfDescribe: "people.setupSelfDescribe", preferNotToSay: "people.setupPreferNotToSay",
} as const;

export const genderLabel = (value: Gender) => t(genderKeys[value]);

export function allowedProfile(
  person: { filterProfile?: PeopleFilterProfile; privateFilterProfile?: PeopleFilterProfile },
  met: boolean,
): PeopleFilterProfile {
  if (!met || !person.privateFilterProfile) return person.filterProfile ?? {};
  const languages = [...new Set([...(person.filterProfile?.languages ?? []), ...(person.privateFilterProfile.languages ?? [])])];
  return { ...person.filterProfile, ...person.privateFilterProfile, languages };
}

export interface FilterProfileValues {
  city: string;
  birthYear: number;
  gender: { kind: Gender; description?: string };
  languages: string[];
}

export type ProfileField = keyof FilterProfileValues;
export type PeopleFilterProfile = Partial<FilterProfileValues>;

export interface PeopleFilters {
  relation: CircleFilter;
  interests: string[];
  distance: number;
  minAge: number;
  maxAge: number;
  gender: Gender | "";
  /** Any of these. */
  languages: string[];
  shared: "" | "communities" | "events";
  meeting: "" | "inPerson" | "online";
}

export const emptyPeopleFilters: PeopleFilters = {
  relation: "all", interests: [], distance: 0, minAge: 0, maxAge: 0, gender: "",
  languages: [], shared: "", meeting: "",
};
const storageKey = "socialhub-people-filters-v1";

export function loadPeopleFilters(): PeopleFilters {
  try {
    // Older versions kept one language.
    const { language, ...saved } = JSON.parse(localStorage.getItem(storageKey) ?? "{}") as Partial<PeopleFilters> & { language?: string };
    return { ...emptyPeopleFilters, ...(language ? { languages: [language] } : {}), ...saved };
  } catch {
    return { ...emptyPeopleFilters };
  }
}

export function storePeopleFilters(filters: PeopleFilters) {
  try { localStorage.setItem(storageKey, JSON.stringify(filters)); } catch { /* Storage may be disabled. */ }
}

export function isFilterReady(field: ProfileField, profile: PeopleFilterProfile | undefined) {
  switch (field) {
    case "birthYear": return !!profile?.birthYear;
    case "city": return !!knownCity(profile?.city);
    case "gender": return !!profile?.gender?.kind && profile.gender.kind !== "preferNotToSay";
    case "languages": return !!profile?.languages?.length;
  }
}

export function activePeopleFilters(saved: PeopleFilters, profile: PeopleFilterProfile | undefined, hasInterests: boolean): PeopleFilters {
  return {
    ...saved,
    interests: hasInterests ? saved.interests : [],
    distance: isFilterReady("city", profile) ? saved.distance : 0,
    minAge: isFilterReady("birthYear", profile) ? saved.minAge : 0,
    maxAge: isFilterReady("birthYear", profile) ? saved.maxAge : 0,
    gender: isFilterReady("gender", profile) ? saved.gender : "",
    languages: isFilterReady("languages", profile) ? saved.languages : [],
  };
}

export function peopleFilterCount(filters: PeopleFilters) {
  return filters.interests.length + [
    filters.relation !== "all", filters.distance, filters.minAge || filters.maxAge, filters.gender,
    filters.languages.length, filters.shared, filters.meeting,
  ].filter(Boolean).length;
}

export function matchesPeopleFilters(
  filter: PeopleFilters,
  mine: PeopleFilterProfile | undefined,
  theirs: PeopleFilterProfile,
  context: { sharedEvent: boolean; sharedCommunity: boolean; meeting?: "inPerson" | "online" },
  year = new Date().getUTCFullYear(),
) {
  if (filter.shared === "events" && !context.sharedEvent) return false;
  if (filter.shared === "communities" && !context.sharedCommunity) return false;
  if (filter.meeting && context.meeting !== filter.meeting) return false;
  if (filter.gender && theirs.gender?.kind !== filter.gender) return false;
  if (filter.languages.length && !theirs.languages?.some((name) => filter.languages.some((wanted) => fold(name) === fold(wanted)))) return false;
  if (filter.minAge || filter.maxAge) {
    const age = theirs.birthYear ? year - theirs.birthYear : undefined;
    if (age === undefined || age < filter.minAge || (filter.maxAge && age > filter.maxAge)) return false;
  }
  if (filter.distance) {
    const origin = knownCity(mine?.city);
    const target = knownCity(theirs.city);
    if (!origin || !target || distanceMetres(origin, target) > filter.distance * 1000) return false;
  }
  return true;
}
