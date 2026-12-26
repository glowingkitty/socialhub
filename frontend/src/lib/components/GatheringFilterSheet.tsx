/** The filters of Events and Spaces in the refined design (docs/ui/refined, `PhFiltEvents`, `PhFiltSpaces`), inside FilterPanel. */
import { useState, type ReactNode } from "react";
import { setSort, sortOf } from "#lib/floating";
import { DISTANCES, eventNarrowingCount, noEventNarrowing, noSpaceNarrowing, spaceNarrowingCount, type EventNarrowing, type EventWhen, type SpaceNarrowing } from "#lib/gathering-filters";
import { sortsFor, type ListSort } from "#lib/list-groups";
import { spaceTypeChoices } from "#lib/space-types";
import { t } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import ChoicePills, { type Choice } from "./ChoicePills";
import FilterPanel from "./FilterPanel";
import { FilterList, FilterListRow, FilterOptions, FilterRow, FilterSlider } from "./FilterParts";
import { SheetToggle } from "./FormSheet";
import { SectionViews } from "./SectionFilter";
import InterestFilter, { InterestOptions } from "./InterestFilter";
import type { ComponentProps } from "react";

const km = (distance: number) => distance ? formatNumber(distance, { style: "unit", unit: "kilometer" }) : t("people.filterAny");

interface Common {
  count: number;
  /** "all", or the one group of your own shown. */
  filter: string;
  onFilter: (filter: string) => void;
  interests: string[];
  options: string[];
  mine: Set<string>;
  onInterests: (interests: string[]) => void;
}
interface EventProps extends Common { value: EventNarrowing; onChange: (value: EventNarrowing) => void; local?: ComponentProps<typeof FilterPanel>["local"]; /** Opens the events' map, on an opened person. */ onMap?: () => void; /** All at one place, in the order of time: neither distance nor order to choose. */ samePlace?: boolean }
interface SpaceProps extends Common { value: SpaceNarrowing; onChange: (value: SpaceNarrowing) => void }

function DistanceRow({ distance, onChange }: { distance: number; onChange: (distance: number) => void }) {
  return <FilterRow icon="route" title={t("people.filterDistance")} value={km(distance)}>
    <FilterSlider min={0} max={DISTANCES.length - 1} values={[DISTANCES.indexOf(distance)]} labels={[t("people.filterDistance")]} valueText={(stop) => km(DISTANCES[stop])}
      onChange={([stop]) => onChange(DISTANCES[stop])} />
  </FilterRow>;
}

/** The pages both share: all tags, and the order of the list. */
function usePages(section: "events" | "spaces", { options, interests, mine, onInterests }: Common) {
  const [page, setPage] = useState<"tags" | "sort" | null>(null);
  const sorts = sortsFor(section);
  const sort = sortOf(section);
  const content: { title: string; content: ReactNode } | null = page === "tags"
    ? { title: t("interests.tags"), content: <InterestOptions options={options} selected={interests} mine={mine} onChange={onInterests} /> }
    : page === "sort" ? { title: t("shell.sort"), content: <FilterOptions single label={t("shell.sort")} options={sorts} selected={[sort]} onChange={([value]) => setSort(section, value as ListSort)} /> } : null;
  return {
    panel: { page: content, onBack: () => setPage(null) },
    tags: <InterestFilter tags options={options} selected={interests} mine={mine} onChange={onInterests} onOpen={() => setPage("tags")} />,
    sortRow: <FilterListRow icon="arrow-up-down" title={t("shell.sort")} value={sorts.find(({ id }) => id === sort)?.label} onOpen={() => setPage("sort")} />,
  };
}

export function EventFilterSheet({ value, onChange, local, onMap, samePlace, ...common }: EventProps) {
  const { filter, onFilter, interests, onInterests, count } = common;
  const pages = usePages("events", common);
  const active = eventNarrowingCount(value) + Number(filter !== "all") + interests.length;
  const whens: Choice[] = [
    { id: "week", icon: "calendar-check", label: t("events.whenWeek") }, { id: "today", icon: "sun", label: t("events.whenToday") },
    { id: "tomorrow", icon: "sunrise", label: t("events.whenTomorrow") }, { id: "weekend", icon: "party-popper", label: t("events.whenWeekend") },
  ];
  return <FilterPanel section="events" count={count} local={local} active={active > 0} activeCount={active} ownSort={!local || samePlace} showLabel={t("events.showEvents", { count })} {...pages.panel}
    onReset={() => { onFilter("all"); onInterests([]); onChange(noEventNarrowing); }}>
    {local && onMap ? <SectionViews filterId={local.id} onMap={onMap} /> : null}
    <FilterRow icon="calendar-days" title={t("events.when")}>
      {/* Pressing the chosen one again shows every day. */}
      <ChoicePills label={t("events.when")} choices={whens} selected={value.when ? [value.when] : []} onChange={(chosen) => onChange({ ...value, when: (chosen.find((id) => id !== value.when) ?? "") as EventWhen })} />
    </FilterRow>
    {pages.tags}
    {samePlace ? null : <DistanceRow distance={value.distance} onChange={(distance) => onChange({ ...value, distance })} />}
    <FilterList>
      <SheetToggle icon="users" checked={value.friends} onChange={(friends) => onChange({ ...value, friends })}>{t("events.filterFriendsGoing")}</SheetToggle>
      <SheetToggle icon="user-check" checked={filter === "going"} onChange={(on) => onFilter(on ? "going" : "all")}>{t("events.filterImGoing")}</SheetToggle>
      <SheetToggle icon="star" checked={filter === "interested"} onChange={(on) => onFilter(on ? "interested" : "all")}>{t("events.filterImInterested")}</SheetToggle>
      {local ? null : pages.sortRow}
    </FilterList>
  </FilterPanel>;
}

export function SpaceFilterSheet({ value, onChange, ...common }: SpaceProps) {
  const { filter, onFilter, interests, onInterests, count } = common;
  const pages = usePages("spaces", common);
  const active = spaceNarrowingCount(value) + Number(filter !== "all") + interests.length;
  return <FilterPanel section="spaces" count={count} active={active > 0} activeCount={active} ownSort showLabel={t("spaces.showSpaces", { count })} {...pages.panel}
    onReset={() => { onFilter("all"); onInterests([]); onChange(noSpaceNarrowing); }}>
    <FilterRow icon="layout-grid" title={t("spaces.type")}>
      <ChoicePills label={t("spaces.type")} choices={spaceTypeChoices()} selected={value.types} onChange={(types) => onChange({ ...value, types })} />
    </FilterRow>
    {pages.tags}
    <DistanceRow distance={value.distance} onChange={(distance) => onChange({ ...value, distance })} />
    <FilterList>
      <SheetToggle icon="door-open" checked={value.open} onChange={(open) => onChange({ ...value, open })}>{t("spaces.openNow")}</SheetToggle>
      <SheetToggle icon="bookmark" checked={filter === "saved"} onChange={(on) => onFilter(on ? "saved" : "all")}>{t("spaces.saved")}</SheetToggle>
      <SheetToggle icon="users" checked={value.friends} onChange={(friends) => onChange({ ...value, friends })}>{t("spaces.filterFriendsBeen")}</SheetToggle>
      {pages.sortRow}
    </FilterList>
  </FilterPanel>;
}
