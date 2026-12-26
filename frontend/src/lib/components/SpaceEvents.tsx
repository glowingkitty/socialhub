import { useId, useState } from "react";
import { REAL_BACKEND } from "#lib/backend";
import { personById } from "#lib/demo";
import { goingPeople } from "#lib/event-people";
import { interestOptions, matchesInterests } from "#lib/interests";
import { matchesGathering } from "#lib/search-text";
import { DEMO_TODAY, DEFAULT_SORT, eventDate } from "#lib/list-groups";
import { gatheringEmptyText } from "#lib/empty-states";
import { eventNarrowingCount, matchesWhen, noEventNarrowing } from "#lib/gathering-filters";
import { t } from "#lib/i18n";
import type { EventItem } from "#lib/types";
import GatheringCard from "./GatheringCard";
import SectionFilter, { FILTER_FROM } from "./SectionFilter";
import { EventFilterSheet } from "./GatheringFilterSheet";

const startOf = (event: EventItem) => event.startsAt ? new Date(event.startsAt) : eventDate(event.date, event.time);

/** The coming events of an opened space, with their own filters once there are more than a few. Everything is narrowed here on the device. */
export default function SpaceEvents({ events, mine, onOpen }: { events: EventItem[]; mine: Set<string>; onOpen: (event: EventItem) => void }) {
  const id = useId();
  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState("all");
  const [interests, setInterests] = useState<string[]>([]);
  const [narrowing, setNarrowing] = useState(noEventNarrowing);
  const now = REAL_BACKEND ? new Date() : DEMO_TODAY;
  const narrowed = eventNarrowingCount(narrowing) > 0;
  const shown = events.filter((event) =>
    (!narrowing.when || matchesWhen(narrowing.when, startOf(event)?.getTime() ?? NaN, event.endsAt ? Date.parse(event.endsAt) : undefined, now)) &&
    (!narrowing.friends || goingPeople(event).length > 0) &&
    (filter === "all" || (!event.dummy && (filter === "going" ? event.going : event.interested || event.rsvp?.mine === "interested"))) &&
    matchesInterests(event.interests, interests) &&
    matchesGathering(query, event, event.hostId ? personById(event.hostId).name : undefined));
  return <>
    <SectionFilter filterId={id} query={query} label={t("common.events")} few={events.length < FILTER_FROM} />
    <EventFilterSheet samePlace count={shown.length} filter={filter} onFilter={setFilter} interests={interests} onInterests={setInterests}
      options={interestOptions(events.map((event) => event.interests), mine)} mine={mine} value={narrowing} onChange={setNarrowing}
      local={{ id, query, onSearch: setQuery, sort: DEFAULT_SORT, onSort: () => {} }} />
    {shown.map((event) => <GatheringCard key={event.id} kind="event" item={event} compact query={query} onOpen={() => onOpen(event)} />)}
    {events.length && !shown.length ? <p className="empty">{gatheringEmptyText("event", { search: query, filter, interests, narrowed })}</p> : null}
  </>;
}
