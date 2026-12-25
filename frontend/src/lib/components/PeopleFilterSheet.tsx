/** The filters of People in the refined design (docs/ui/refined, `PhFiltPeople`), inside FilterPanel. */
import { useState, type ReactNode } from "react";
import { setSort, sortOf } from "#lib/floating";
import { sortsFor, type ListSort } from "#lib/list-groups";
import type { CircleFilter } from "#lib/circles";
import { t } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import type { LucideName } from "./Lucide";
import {
  emptyPeopleFilters, genderLabel, genders, isFilterReady, peopleFilterCount, type PeopleFilterProfile, type PeopleFilters, type ProfileField,
} from "#lib/people-filters";
import ChoicePills from "./ChoicePills";
import FilterPanel from "./FilterPanel";
import { FilterList, FilterListRow, FilterOptions, FilterRow, FilterSlider } from "./FilterParts";
import InterestFilter, { InterestOptions } from "./InterestFilter";
import PeopleFilterSetup, { type SetupField } from "./PeopleFilterSetup";

interface Props {
  filters: PeopleFilters;
  profile?: PeopleFilterProfile;
  languages: string[];
  interests: string[];
  mine: Set<string>;
  count: number;
  onChange: (filters: PeopleFilters) => void;
}

/** The slider's stops in km; the far end means any distance (stored as 0). */
const DISTANCES = [5, 10, 25, 50, 100, 250, 500, 0];
/** The ages the slider covers; an end handle means "or younger" and "or older" (stored as 0). */
const AGES = [16, 80] as const;
const RELATIONS: { id: CircleFilter; icon: LucideName; label: () => string }[] = [
  { id: "all", icon: "navigation", label: () => t("people.filterNearby") },
  { id: "close", icon: "heart", label: () => t("people.filterClose") },
  { id: "met", icon: "users", label: () => t("profile.relationMet") },
  { id: "following", icon: "bell", label: () => t("people.filterFollowing") },
  { id: "discover", icon: "compass", label: () => t("people.filterDiscover") },
  { id: "connections", icon: "book-user", label: () => t("people.filterConnections") },
];
type Page = "interests" | "gender" | "languages" | "shared" | "meeting" | "sort" | "profile";
const km = (distance: number) => distance ? formatNumber(distance, { style: "unit", unit: "kilometer" }) : t("people.filterAny");

export default function PeopleFilterSheet({ filters, profile, languages, interests, mine, count, onChange }: Props) {
  const [page, setPage] = useState<Page | null>(null);
  const [setup, setSetup] = useState<SetupField | null>(null);
  const active = peopleFilterCount(filters);
  const sorts = sortsFor("people");
  const sort = sortOf("people");
  const any = t("people.filterAny");
  function change<K extends keyof PeopleFilters>(key: K, value: PeopleFilters[K]) { onChange({ ...filters, [key]: value }); }
  /** A filter needs the same detail from you first; until then its place says so. */
  const needs = (field: ProfileField, prompt: string, control: ReactNode) => isFilterReady(field, profile) ? control
    : <button type="button" className="filter-setup" onClick={() => setSetup(field)}>{prompt}</button>;
  const opened = (field: ProfileField, next: Page) => () => isFilterReady(field, profile) ? setPage(next) : setSetup(field);

  const names = [...new Set([...languages, ...filters.languages])];
  const shared = [{ id: "", label: any }, { id: "communities", label: t("people.filterCommunities") }, { id: "events", label: t("people.filterEvents") }];
  const meeting = [{ id: "", label: any }, { id: "inPerson", label: t("people.filterInPerson") }, { id: "online", label: t("people.filterOnline") }];
  const sharedGenders = [{ id: "", label: any }, ...genders.filter((gender) => gender !== "preferNotToSay").map((gender) => ({ id: gender, label: genderLabel(gender) }))];
  const from = filters.minAge ? Math.min(Math.max(filters.minAge, AGES[0]), AGES[1]) : AGES[0];
  const to = filters.maxAge ? Math.max(Math.min(filters.maxAge, AGES[1]), from) : AGES[1];
  const older = `${AGES[1]}+`;
  const stop = Math.max(0, DISTANCES.indexOf(filters.distance));

  // Drawn with the page it was opened from: the sheet shows either a page or the filters, never both.
  const setupDialog = setup ? <PeopleFilterSetup field={setup} onClose={() => setSetup(null)} /> : null;

  const pages: Record<Page, () => { title: string; content: ReactNode }> = {
    interests: () => ({ title: t("interests.title"), content: <InterestOptions options={interests} selected={filters.interests} mine={mine} onChange={(value) => change("interests", value)} /> }),
    gender: () => ({ title: t("people.filterGender"), content: <FilterOptions single label={t("people.filterGender")} options={sharedGenders} selected={[filters.gender]} onChange={([value]) => change("gender", value as PeopleFilters["gender"])} /> }),
    languages: () => ({ title: t("people.filterLanguages"), content: <FilterOptions label={t("people.filterLanguages")} options={names.map((name) => ({ id: name, label: name }))} selected={filters.languages} onChange={(value) => change("languages", value)} /> }),
    shared: () => ({ title: t("people.filterShared"), content: <FilterOptions single label={t("people.filterShared")} options={shared} selected={[filters.shared]} onChange={([value]) => change("shared", value as PeopleFilters["shared"])} /> }),
    meeting: () => ({ title: t("people.filterMeeting"), content: <FilterOptions single label={t("people.filterMeeting")} options={meeting} selected={[filters.meeting]} onChange={([value]) => change("meeting", value as PeopleFilters["meeting"])} /> }),
    sort: () => ({ title: t("shell.sort"), content: <FilterOptions single label={t("shell.sort")} options={sorts} selected={[sort]} onChange={([value]) => setSort("people", value as ListSort)} /> }),
    // Your own details that make filters work (PeopleFilterSetup), one row each.
    profile: () => ({ title: t("people.setupTitle"), content: <><FilterList>
      <FilterListRow icon="sparkles" title={t("interests.title")} onOpen={() => setSetup("interests")} />
      <FilterListRow icon="map-pin" title={t("people.setupCityLabel")} onOpen={() => setSetup("city")} />
      <FilterListRow icon="cake" title={t("people.setupBirthYearLabel")} onOpen={() => setSetup("birthYear")} />
      <FilterListRow icon="venus-and-mars" title={t("people.filterGender")} onOpen={() => setSetup("gender")} />
      <FilterListRow icon="languages" title={t("people.filterLanguages")} onOpen={() => setSetup("languages")} />
    </FilterList>{setupDialog}</> }),
  };

  return <FilterPanel section="people" count={count} activeCount={active} active={active > 0} ownSort
    showLabel={t("people.filterShowPeople", { count })} page={page ? pages[page]() : null} onBack={() => setPage(null)}
    onReset={() => onChange(emptyPeopleFilters)}>
    <FilterRow icon="users" title={t("people.filterShow")}>
      <ChoicePills single label={t("people.connections")} selected={[filters.relation]} onChange={([value]) => change("relation", value as CircleFilter)}
        choices={RELATIONS.map(({ id, icon, label }) => ({ id, icon, label: label() }))} />
    </FilterRow>
    {mine.size ? <InterestFilter options={interests} selected={filters.interests} mine={mine} onChange={(value) => change("interests", value)} onOpen={() => setPage("interests")} />
      : <FilterRow icon="sparkles" title={t("interests.title")}><button type="button" className="filter-setup" onClick={() => setSetup("interests")}>{t("people.setupInterests")}</button></FilterRow>}
    <FilterRow icon="route" title={t("people.filterDistance")} value={isFilterReady("city", profile) ? km(filters.distance) : undefined}>
      {needs("city", t("people.setupCity"), <FilterSlider min={0} max={DISTANCES.length - 1} values={[filters.distance ? stop : DISTANCES.length - 1]} labels={[t("people.filterDistance")]}
        valueText={(value) => km(DISTANCES[value])} onChange={([value]) => change("distance", DISTANCES[value])} />)}
    </FilterRow>
    <FilterRow icon="cake" title={t("people.filterAge")} value={!isFilterReady("birthYear", profile) ? undefined : filters.minAge || filters.maxAge ? `${from} – ${to === AGES[1] ? older : to}` : any}>
      {needs("birthYear", t("people.setupBirthYear"), <FilterSlider min={AGES[0]} max={AGES[1]} values={[from, to]} labels={[t("people.filterMinAge"), t("people.filterMaxAge")]}
        valueText={(value) => value === AGES[1] ? older : String(value)}
        onChange={([low, high]) => onChange({ ...filters, minAge: low === AGES[0] ? 0 : low, maxAge: high === AGES[1] ? 0 : high })} />)}
    </FilterRow>
    <FilterList>
      <FilterListRow icon="venus-and-mars" title={t("people.filterGender")} value={filters.gender ? genderLabel(filters.gender) : any} onOpen={opened("gender", "gender")} />
      <FilterListRow icon="languages" title={t("people.filterLanguages")} value={filters.languages.length ? String(filters.languages.length) : any} onOpen={opened("languages", "languages")} />
      <FilterListRow icon="arrow-up-down" title={t("shell.sort")} value={sorts.find(({ id }) => id === sort)?.label} onOpen={() => setPage("sort")} />
      <FilterListRow icon="calendar-check" title={t("people.filterShared")} value={filters.shared ? shared.find(({ id }) => id === filters.shared)?.label : any} onOpen={() => setPage("shared")} />
      <FilterListRow icon="heart-handshake" title={t("people.filterMeeting")} value={filters.meeting ? meeting.find(({ id }) => id === filters.meeting)?.label : any} onOpen={() => setPage("meeting")} />
      <FilterListRow icon="user-round" title={t("people.setupTitle")} onOpen={() => setPage("profile")} />
    </FilterList>
    {setupDialog}
  </FilterPanel>;
}
