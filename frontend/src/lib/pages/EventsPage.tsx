import CatalogRemoval from "#lib/components/CatalogRemoval";
import SpacePhotos from "#lib/components/SpacePhotos";
import { catalogPhotosOff } from "#lib/media";
import { API_URL } from "#lib/backend/mode";
import { congressEvents } from "#lib/conference-schedule";
import { sessionCache } from "#lib/conference-cache";
import { loadSchedule, rememberSessions } from "#lib/conference";
import ConferenceChanges from "#lib/components/ConferenceChanges";
import ImportedFooter from "#lib/components/ImportedFooter";
import TicketBadge from "#lib/components/TicketBadge";

import EventSchedule from "#lib/components/EventSchedule";
import NavigateAction from "#lib/components/NavigateAction";
import GatheringShare from "#lib/components/GatheringShare";
import DummyLabel, { DummyHint } from "#lib/components/DummyLabel";
import { useGuestAccount } from "#lib/backend/guest";
import { me as sampleMe } from "#lib/fixtures";
import { FILLER_HINT, fillerEvents, fillerGroups, withFiller } from "#lib/demo-filler";
import { Highlight } from "#lib/search";
import { matchesGathering, matchesSearch } from "#lib/search-text";
import { backend, REAL_BACKEND } from "#lib/backend";
import { notify } from "#lib/demo";
import FilterPanel from "#lib/components/FilterPanel";
import InterestFilter from "#lib/components/InterestFilter";
import InterestChips from "#lib/components/InterestChips";
import { interestOptions, matchesInterests, ownMatchKeys } from "#lib/interests";
import { Fragment, useEffect, useId, useState } from "react";
import { useStore } from "#lib/store";
import { useMutableState } from "./page-state";
import "./EventsPage.css";
import { AudienceBadge, EventActions, EventCalendar, EventLinks, EventRsvp, hiddenAddressText, rsvpSummary } from "#lib/components/EventDetailParts";
import { t, useLanguage } from "#lib/i18n";
import ItemNotices from "#lib/components/ItemNotices";
import MediaBadges from "#lib/components/MediaBadges";
import { postMedia } from "#lib/demo-post-store";
import type { Post } from "#lib/types";
import Icon from "#lib/components/Icon";
import PaneClose from "#lib/components/PaneClose";
import { sectionHref } from "#lib/navigation";
import GatheringUnavailable from "#lib/components/GatheringUnavailable";
import { panels, openPanel, closePanel } from "#lib/panels";
import { goto } from "#lib/router";
import { demo, ui, personById, saveDemo } from "#lib/demo";
import GatheringCard from "#lib/components/GatheringCard";
import JoinButton from "#lib/components/JoinButton";
import { goingPeople, interestedPeople } from "#lib/event-people";
import { joinedFirst, pastJoined, splitByTime, upcomingJoined, UPCOMING_SHOWN } from "#lib/joined";
import { eventClock, eventStart, knownEvents } from "#lib/event-history";
import SegmentedSwitch from "#lib/components/SegmentedSwitch";
import SectionHeader from "#lib/components/SectionHeader";
import CardList from "#lib/components/CardList";
import { applyJoined } from "#lib/join-state";
import CommunityMap from "#lib/components/CommunityMap";
import { floating, profileViewsOf, setMapView, sortOf } from "#lib/floating";
import SectionOverview, { mapLocationFilter, type MapLocationFilter } from "#lib/components/SectionOverview";
import SectionList from "#lib/components/SectionList";
import ViewControls from "#lib/components/ViewControls";
import SectionFilter, { FILTER_FROM } from "#lib/components/SectionFilter";
import { DEMO_TODAY, distanceKm, eventDate, flatList, groupByPlace, groupByUpcoming, type ListGroup } from "#lib/list-groups";
import { knownCity } from "#lib/places";
import { gatheringPoint } from "#lib/gathering-geo";
import { circleContext } from "#lib/circles";
import { shownAround } from "#lib/shown-around";
import type { EventItem } from "#lib/types";
import { REFINED } from "#lib/refined";
import { EventFilterSheet } from "#lib/components/GatheringFilterSheet";
import { eventNarrowingCount, matchesWhen, noEventNarrowing, withinDistance } from "#lib/gathering-filters";
import EventOpen from "#lib/components/EventOpen";
import { avatarSrc, pictureSrc } from "#lib/media";
import { gatheringEmptyText } from "#lib/empty-states";
import { OfflineBanner } from "../components/OfflineBanner";
import { connectivity, offlineFeed } from "../offline";
interface Props {
  initialSelectedId?: string;
  inShell?: boolean;
  panel?: boolean;
  onClose?: () => void;
  backLabel?: string;
  /** A profile's Events tab (upcoming and past, the device's history included); `empty` is its
   * text when there's nothing at all (no search), `own` the account's own profile. */
  profile?: { personId: string; items: EventItem[]; empty?: string; own?: boolean };
}

export type TimeScope = "upcoming" | "past";

/** The Upcoming / Past switch above a profile's events and My events (Apple EventTimeSwitch). */
export function EventTimeSwitch({ value, onChange }: { value: TimeScope; onChange: (value: TimeScope) => void }) {
  return (
    <div className="sc-eventspage time-switch">
      <SegmentedSwitch label={t("events.timeScope")} testId="events-time" value={value} onChange={onChange}
        options={[{ id: "upcoming", label: t("events.timeUpcoming") }, { id: "past", label: t("events.timePast") }]} />
    </div>
  );
}

export default function EventsPage({
  initialSelectedId,
  inShell = false,
  panel = false,
  onClose,
  backLabel,
  profile,
}: Props) {
  useStore();
  useLanguage();
  backLabel ??= t("common.events");
  const inProfile = !!profile;
  const sample = !!useGuestAccount();
  const state = useMutableState(() => ({
    /** My events (from "Show all" under My upcoming events), and which half a list shows. */
    mine: false,
    time: "upcoming" as TimeScope,
    locationFilter: undefined as MapLocationFilter | undefined,
    selectionOverride: null as string | null,
    filter: "all",
    interests: [] as string[],
    narrowing: noEventNarrowing,
  }));
  // A profile: upcoming (as listed) or past (newest first, the device's history included).
  const profileTime = profile ? splitByTime(profile.items, eventClock(), eventStart) : undefined;
  const pastProfile = !!profile && state.time === "past";
  // The live catalog is public. Filler is only used in demo mode.
  const base = profileTime?.[state.time] ?? [
    ...(REAL_BACKEND ? demo.events.filter(item => !!item.body || !!item.imported) : withFiller(demo.events, fillerEvents)),
    // The built-in 40C3 snapshot is the demo's; the real backend sends the programme (conference.ts).
    ...(REAL_BACKEND ? [] : congressEvents),
  ];
  const known = new Set(base.map((item) => item.id));
  const allItems = profile ? base : [...base, ...[...sessionCache.values()].filter((item) => !known.has(item.id))];
  useEffect(() => {
    if (!panel && (!sample || REAL_BACKEND)) void backend().events?.refresh().catch((error: Error) => notify(error.message));
  }, [panel, inProfile, sample]);

  applyJoined(demo.joinedListings ?? []);

  const profileView = profile ? profileViewsOf(profile.personId).events : undefined;
  const filters = profileView ?? state;
  const filterId = useId();
  const mine = ownMatchKeys(demo.me);
  // The shell's map button expands the overview map to full screen (list mode only).

  function expandMap(expanded: boolean) {
    if (profileView) profileView.map = expanded;
    else setMapView("events", expanded);
  }
  let selected = !profile ? knownEvents(allItems).find(
    (item) =>
      item.id ===
      (state.selectionOverride ??
        initialSelectedId ??
        (inShell ? "" : demo.selectedEvent)),
  ) : undefined;

  // A conference's programme comes from the server (sessions are never in the events list).
  const conferenceParent = !!selected?.conference && !selected.parentEventId && REAL_BACKEND;
  const selectedId = selected?.id;
  useEffect(() => {
    if (conferenceParent && selectedId) void loadSchedule(selectedId).catch((error: Error) => notify(error.message));
  }, [conferenceParent, selectedId]);
  // A session opened by id (a reminder, a link) that no list has yet.
  const wanted = panel && REAL_BACKEND && !selected ? initialSelectedId : undefined;
  useEffect(() => {
    if (wanted) void backend().events?.get?.(wanted).then((event) => { if (event) rememberSessions([event]); }).catch(() => {});
  }, [wanted]);
  // Your connections who are going (real events), or the sample's familiar faces.
  const fillerSelected = !!selected?.dummy;
  const sessions = selected
    ? allItems.filter((item) => item.parentEventId === selected.id).sort((a, b) => (a.startsAt ?? "").localeCompare(b.startsAt ?? ""))
    : [];
  const familiar = selected ? goingPeople(selected) : [];
  const interestedMet = selected ? interestedPeople(selected).filter((id) => !familiar.includes(id)) : [];
  const cover = selected ? (selected.cover ? postMedia({ id: selected.id } as Post)[0]?.feed : selected.image ? pictureSrc(`event/${selected.id}`, selected.image) : undefined) : undefined;
  const spacePhotos = catalogPhotosOff ? [] : selected?.photos ?? [];
  const snapshot = selected?.live && selected.audience === "public" && selected.latitude !== undefined && selected.longitude !== undefined
    ? `${API_URL}/public/map-images/event/${encodeURIComponent(selected.id)}` : undefined;
  const parent = panel ? new URLSearchParams(location.search).getAll("from").at(-1) : undefined;
  const parentQuery = parent?.startsWith("profile:") ? profileViewsOf(parent.slice("profile:".length)).events.query : undefined;
  const query = profileView?.query ?? parentQuery ?? ui.search;
  const matchingHosts = selected && query.trim()
    ? [...new Set([selected.host, selected.hostId ? personById(selected.hostId).name : undefined])]
        .filter((host): host is string => !!host && matchesSearch(query, host))
    : [];
  // Conference sessions are only found by searching (the server's search, the demo's own programme).
  const searchText = query.trim();
  const [found, setFound] = useState<EventItem[]>([]);
  useEffect(() => {
    const search = backend().events?.search;
    if (!REAL_BACKEND || profile || searchText.length < 2 || !search) { setFound([]); return; }
    let current = true;
    const timer = setTimeout(() => {
      void search(searchText).then((list) => {
        if (!current) return;
        const sessionsFound = list.filter((item) => item.parentEventId);
        rememberSessions(sessionsFound);
        setFound(sessionsFound);
      }).catch(() => {});
    }, 250);
    return () => { current = false; clearTimeout(timer); };
  }, [searchText, profile]);
  const sessionResults = profile || searchText.length < 2 ? []
    : REAL_BACKEND ? found
      : congressEvents.filter((item) => item.parentEventId && matchesGathering(searchText, item, item.host));
  const mapExpanded = allItems.length > 0 && (profileView?.map ?? (!!floating.maps.events && !panel));
  const visibleParentIds = new Set(allItems.filter((item) => !item.parentEventId).map((item) => item.id));
  const itemEventDate = (event: EventItem) => event.startsAt ? new Date(event.startsAt) : eventDate(event.date, event.time);
  const eventPlace = (item: EventItem) => item.latitude !== undefined && item.longitude !== undefined
    ? { latitude: item.latitude, longitude: item.longitude } : undefined;
  const today = REAL_BACKEND ? new Date() : DEMO_TODAY;
  const narrowed = eventNarrowingCount(state.narrowing) > 0;
  const around = sample ? { city: circleContext(sampleMe).city, point: knownCity(circleContext(sampleMe).city) } : shownAround();
  const cityHere = around.point;
  const listed = allItems.filter(
    (item) =>
      (!narrowed || (matchesWhen(state.narrowing.when, itemEventDate(item)?.getTime() ?? NaN, item.endsAt ? Date.parse(item.endsAt) : undefined, today) &&
        (!state.narrowing.friends || goingPeople(item).length > 0) &&
        withinDistance(state.narrowing.distance, cityHere, REAL_BACKEND && !item.dummy ? eventPlace(item) : gatheringPoint(item), distanceKm))) &&
      (!item.parentEventId || !visibleParentIds.has(item.parentEventId)) &&
      (filters.filter === "all" || !item.dummy && (filters.filter === "going" ? item.going : (item.interested || item.rsvp?.mine === "interested"))) &&
      matchesInterests(item.interests, state.interests) &&
      matchesGathering(query, item, item.hostId ? personById(item.hostId).name : undefined),
  );
  const items = filters.filter === "all" && !state.interests.length && !narrowed
    ? [...listed, ...sessionResults.filter((session) => !listed.some((item) => item.id === session.id))] : listed;

  // The list: nearby first (by city), upcoming (by week) or A–Z (flat).
  // Created and real events are on the map only with a found place (never a made-up spot).
  // Sessions of a conference are never pins: the conference is one.
  const mapItems = items.filter((item) => !item.parentEventId && (!item.body || item.latitude !== undefined));
  const sort = profileView?.sort ?? sortOf("events");
  const here = around.city;
  const group = (list: EventItem[], filler: boolean): ListGroup<EventItem>[] =>
    sort === "upcoming"
      ? groupByUpcoming(list, (item) => item.startsAt ? new Date(item.startsAt) : eventDate(item.date, item.time), REAL_BACKEND && !filler ? new Date() : DEMO_TODAY)
      : sort === "name"
        ? flatList(list, (a, b) => a.title.localeCompare(b.title))
        : groupByPlace("events", list, (item) => (REAL_BACKEND && !filler ? { point: eventPlace(item) } : { point: gatheringPoint(item) }), here, undefined, undefined, around.point);
  const listItems = state.locationFilter ? items.filter(item => state.locationFilter!.ids.has(item.id)) : items;
  const byDate = (item: EventItem) => itemEventDate(item)?.getTime() ?? Infinity;
  // "My upcoming events" tops the unfiltered Events tab, whatever city they are in.
  const startOf = (item: EventItem) => itemEventDate(item)?.getTime() ?? Infinity;
  const now = (REAL_BACKEND ? new Date() : DEMO_TODAY).getTime();
  const upcoming = !profile && !state.locationFilter && !query.trim() && filters.filter === "all" && !state.interests.length && !narrowed
    ? upcomingJoined([...items, ...allItems.filter((item) => item.parentEventId && !items.some((other) => other.id === item.id))], now, startOf) : [];
  const shownMine = upcoming.slice(0, UPCOMING_SHOWN);
  const mineGroup: ListGroup<EventItem>[] = (REFINED ? [
    { key: "mine", heading: { title: t("events.youreGoing") }, items: shownMine.filter((item) => item.going) },
    { key: "interested", heading: { title: t("events.rsvpInterested") }, items: shownMine.filter((item) => !item.going) },
  ] : [{ key: "mine", heading: { title: t("events.myUpcoming") }, items: shownMine }]).filter((entry) => entry.items.length);
  const mineIds = new Set(shownMine.map((item) => item.id));
  const nearbyItems = items.filter((item) => !mineIds.has(item.id));
  const groups = pastProfile
    ? flatList(listItems, (a, b) => eventStart(b) - eventStart(a) || a.title.localeCompare(b.title))
    : state.locationFilter
    ? flatList(listItems, (a, b) => byDate(a) - byDate(b) || a.title.localeCompare(b.title))
    : [...mineGroup, ...group(joinedFirst(nearbyItems.filter(item => !item.dummy), startOf), false), ...fillerGroups(group(nearbyItems.filter(item => item.dummy), true))];
  // My events: everything you go to or are interested in (upcoming), or what you went to,
  // were interested in or host (past, newest first, from this device's history too).
  const mineView = !profile && state.mine;
  const myEvents = mineView
    ? state.time === "past"
      ? pastJoined(knownEvents(allItems), now, startOf, (item) => !!item.own || (!!item.hostId && item.hostId === demo.me.id))
      : upcomingJoined(allItems, now, startOf)
    : [];
  // The event open in the side panel stays highlighted on the overview map.
  const openId = panels.selected?.kind === "event" ? panels.selected.id : "";

  function select(id: string) {
    if (profile) {
      void openPanel({ kind: "event", id }, { preserveParent: true });
      return;
    }
    if (inShell || panel) {
      if (id) openPanel({ kind: "event", id });
      else (onClose || closePanel)();
      return;
    }
    if (initialSelectedId !== undefined) state.selectionOverride = id;
    else demo.selectedEvent = id;
    saveDemo();
  }

  function openScheduleItem(id: string) {
    if (panel || inShell) void openPanel({ kind: "event", id }, { preserveParent: true });
    else select(id);
  }

  function venue(id: string) {
    if (panel) {
      openPanel({ kind: "space", id });
      return;
    }
    demo.selectedSpace = id;
    saveDemo();
    goto(sectionHref("spaces", { query: { panel: `space:${id}` } }));
  }

  function showMine(open: boolean) {
    state.mine = open;
    state.time = "upcoming";
    document.querySelector("[data-scroll-owner]")?.scrollTo({ top: 0 });
  }

  // Opened by id (a chat mention) but not in this account's list: say so instead of a list.
  if (panel && initialSelectedId && !selected)
    return <GatheringUnavailable kind="event" backLabel={backLabel} onBack={onClose || closePanel} />;

  if (REFINED && selected) {
    const event = selected;
    // Still to come: at the same space or by the same host, soonest first.
    const more = allItems.filter((item) => item.id !== event.id && !item.dummy && !item.parentEventId && startOf(item) >= now &&
      (!!event.spaceId && item.spaceId === event.spaceId || !!event.hostId && item.hostId === event.hostId)).sort((a, b) => startOf(a) - startOf(b)).slice(0, 6);
    return <>
      {connectivity.offline && <OfflineBanner text={offlineFeed()} />}
      <EventOpen key={event.id} event={event} sessions={sessions} hasConference={!!event.parentEventId && visibleParentIds.has(event.parentEventId)}
        interested={interestedMet} more={more} hosts={matchingHosts} query={query} mine={mine} sample={sample} backLabel={backLabel}
        onBack={() => select("")} onSpace={venue} onEvent={openScheduleItem}
        onPerson={(id) => panel ? void openPanel({ kind: "profile", id }) : goto(sectionHref("people", { query: { person: id, panel: `profile:${id}` } }))} />
    </>;
  }

  return (
    <>
      {connectivity.offline && <OfflineBanner text={offlineFeed()} />}
      <div
        className={[
          "sc-eventspage",
          "gathering-layout",
          profile ? "profile-view-section" : "",
          !!selected ? "has-selection" : "",
          initialSelectedId !== undefined && !panel ? "standalone" : "",
          panel ? "panel-only" : "",
        ]
          .filter(Boolean)
          .join(" ")}
      >
        {selected ? (
          <>
            {!panel && <aside
              aria-label={t("events.nearby")}
              className={["sc-eventspage", "detail-rail"]
                .filter(Boolean)
                .join(" ")}
            >
              <CommunityMap
                kind={"event"}
                items={mapItems}
                selectedId={selected.id}
                onSelect={select}
              ></CommunityMap>
              <div
                className={["sc-eventspage", "rail-cards"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {items.map((item, __index) => (
                  <Fragment key={__index}>
                    <GatheringCard
                      dummy={!!item.dummy}
                      kind={"event"}
                      item={item}
                      compact
                      query={query}
                      onOpen={() => select(item.id)}
                    ></GatheringCard>
                  </Fragment>
                ))}
              </div>
            </aside>}
            <article
              className={["sc-eventspage", "detail"].filter(Boolean).join(" ")}
            >
              {!selected.parentEventId && <div className="sc-eventspage compact-location">
                <CommunityMap kind="event" items={[selected]} selectedId={selected.id} onSelect={select} />
              </div>}
              <button
                onClick={() => select("")}
                aria-label={t("events.backTo", { label: backLabel })}
                className={["sc-eventspage", "back"].filter(Boolean).join(" ")}
              >
                <PaneClose />
                <Icon name={"memberBack"} width={14} height={24}></Icon>
                {backLabel}
              </button>
              <div
                className={["sc-eventspage", "detail-grid"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <div
                  className={["sc-eventspage", "overview", cover || spacePhotos.length || snapshot ? "" : "no-hero"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {cover ? (
                    <span className="event-cover">
                    <img
                      src={cover}
                      alt={selected.title}
                      className={["sc-eventspage", "hero"]
                        .filter(Boolean)
                        .join(" ")}
                    />
                    <MediaBadges ai={selected.ai} />
                    </span>
                  ) : <SpacePhotos key={selected.id} title={selected.venue || selected.title} photos={spacePhotos}
                    fallback={snapshot && <span className="event-cover">
                      <img className="sc-eventspage hero" src={snapshot} alt={t("places.mapOfLocation")}
                        onError={event => { event.currentTarget.hidden = true; }} />
                      {/* i18n-ignore: OpenStreetMap attribution */}
                      <span className="gathering-map-credit">© OpenStreetMap</span>
                    </span>} />}
                  <h1 className={["sc-eventspage"].filter(Boolean).join(" ")}>
                    <Highlight text={selected.title} query={query} />
                  </h1>
                  {fillerSelected ? <DummyLabel /> : null}
                  <p className="gathering-subtitle">{[selected.date, selected.time, selected.venue].filter(Boolean).join(" · ")}</p>
                  {(selected.ticketRequired || selected.cancelled) && <p className="event-flags">
                    {selected.cancelled && <span className="event-cancelled">{t("events.cancelled")}</span>}
                    {selected.ticketRequired && <TicketBadge />}
                  </p>}
                  {selected.imported && <ConferenceChanges eventId={selected.id} />}
                  {!selected.listingSource || (selected.imported && (interestedMet.length || familiar.length)) ? <><div
                    className={["sc-eventspage", "attending"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {[...interestedMet, ...familiar].slice(0, 3).map((id, __index) => (
                      <Fragment key={__index}>
                        <a
                          href={sectionHref("people", {
                            query: { person: id, panel: `profile:${id}` },
                          })}
                          aria-label={t("events.viewProfile", { name: personById(id).name })}
                          onClick={(e) => {
                            if (panel) {
                              e.preventDefault();
                              openPanel({ kind: "profile", id });
                            }
                          }}
                          className={["sc-eventspage"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          <img
                            src={avatarSrc(personById(id))}
                            alt={personById(id).name}
                            className={["sc-eventspage"]
                              .filter(Boolean)
                              .join(" ")}
                          />
                        </a>
                      </Fragment>
                    ))}
                    <span
                      className={["sc-eventspage"].filter(Boolean).join(" ")}
                    >
                      {interestedMet.length ? (
                        <>{interestedMet.length > 1 ? t("events.metInterestedMore", { name: personById(interestedMet[0]).name.split(" ")[0], count: interestedMet.length - 1 }) : t("events.metInterestedOne", { name: personById(interestedMet[0]).name.split(" ")[0] })}{/* i18n-ignore: separator */}{selected.imported && !selected.rsvp && !familiar.length ? "" : ` · ${t("events.rsvpSummary", { going: familiar.length || selected.rsvp?.going || 0 })}`}</>
                      ) : familiar.length ? (
                        <>{/* i18n-ignore: separator */}{familiar.length > 1 ? t("events.familiarGoingMore", { name: personById(familiar[0]).name.split(" ")[0], count: familiar.length - 1 }) : t("events.familiarGoingOne", { name: personById(familiar[0]).name.split(" ")[0] })}{selected.rsvp ? ` · ${rsvpSummary(selected)}` : ""}</>
                      ) : selected.rsvp ? (
                        <>{rsvpSummary(selected)}</>
                      ) : (
                        <>
                          {selected.going
                            ? t("events.youreGoing")
                            : t("events.beFirst")}
                        </>
                      )}
                    </span>
                  </div>
                  </> : null}
                  <div className="event-join"><JoinButton key={selected.id} event={selected} /></div>
                  <div className="gathering-action-row">
                    {!selected.listingSource && <EventRsvp key={selected.id} event={selected} disabled={sample || fillerSelected} />}
                    {!fillerSelected && <GatheringShare kind="event" id={selected.id} audience={selected.audience}
                      authorId={selected.hostId} own={selected.own || selected.hostId === demo.me.id} round />}
                    {!selected.addressHidden && !selected.body?.online && !selected.parentEventId && selected.address && (
                      <NavigateAction place={{ name: selected.venue || selected.address, address: selected.address,
                        latitude: selected.latitude, longitude: selected.longitude }} />
                    )}
                    {!fillerSelected && <EventCalendar event={selected} sample={sample} />}
                  </div>
                  {fillerSelected ? <DummyHint>{FILLER_HINT.event}</DummyHint> : null}
                  {!selected.listingSource ? <AudienceBadge event={selected} /> : null}
                  {selected.status && selected.moderationReason ? <p className="event-muted event-moderation">{selected.moderationReason}</p> : null}
                </div>
                <div
                  className={["sc-eventspage", "information"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {selected.description && <p className="sc-eventspage"><Highlight text={selected.description} query={query} /></p>}
                  {selected.parentEventId && visibleParentIds.has(selected.parentEventId) && <button type="button" className="button outline conference-back" onClick={() => openScheduleItem(selected.parentEventId!)}>
                    {t("events.viewConferenceSchedule")}
                  </button>}
                  {!!sessions.length && <EventSchedule key={selected.id} sessions={sessions} conference={selected.conference} locked={!selected.going && !selected.interested} onOpen={openScheduleItem} />}
                  <InterestChips items={(selected.interests ?? []).map((key) => ({ key, private: false }))} mine={mine} />
                  {matchingHosts.map((host) => <p key={host}><Highlight text={host} query={query} /></p>)}
                  <EventLinks event={selected} />
                  {!selected.addressHidden && selected.spaceId && demo.spaces.some((space) => space.id === selected.spaceId) ? (
                    <div className="event-space-card" data-testid="event-space-card">
                      <span className="sc-eventspage eyebrow">{t("events.atSpace")}</span>
                      <GatheringCard kind="space" item={demo.spaces.find((space) => space.id === selected.spaceId)!} compact
                        onOpen={() => venue(selected.spaceId)} />
                    </div>
                  ) : null}
                  {selected.parentEventId && selected.listingSource ? (
                    <div className="sc-eventspage venue">
                      <span className="sc-eventspage eyebrow">{t("events.fieldLocation")}</span>
                      <strong>{selected.venue || t("events.roomPending")}</strong>
                      {selected.host && <p>{t("events.organisedBy", { name: selected.host })}</p>}
                    </div>
                  ) : selected.body ? (
                    selected.body.online ? (
                      <div className="sc-eventspage venue"><span className="sc-eventspage eyebrow">{t("events.onlineEvent")}</span></div>
                    ) : (<>
                      <div className="sc-eventspage venue" data-address-hidden={selected.addressHidden || undefined}>
                        <span className="sc-eventspage eyebrow">{t("events.whereMeeting")}</span>
                        {selected.addressHidden ? (<>
                          <strong>{t("events.addressArea")}</strong>
                          <p className="sc-eventspage event-muted" data-testid="address-hidden">{hiddenAddressText(selected)}</p>
                        </>) : (<>
                          {selected.venue ? <strong>{selected.venue}</strong> : null}
                          <p className="sc-eventspage"><Highlight text={selected.address} query={query} /></p>
                        </>)}
                      </div>
                      {selected.latitude !== undefined ? (
                        <CommunityMap kind={"event"} items={[selected]} selectedId={selected.id} onSelect={select}></CommunityMap>
                      ) : null}
                    </>)
                  ) : (<>
                  <div
                    className={["sc-eventspage", "venue"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    <span
                      className={["sc-eventspage", "eyebrow"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("events.whereMeeting")}
                    </span>
                    {selected.spaceId ? (
                      <button type="button" onClick={() => venue(selected!.spaceId)} className="sc-eventspage">
                        <Highlight text={selected.venue} query={query} />{" ↗"}
                      </button>
                    ) : <strong>{selected.venue}</strong>}
                    <p className={["sc-eventspage"].filter(Boolean).join(" ")}>
                      <Highlight text={selected.address} query={query} />
                    </p>
                  </div>
                  <CommunityMap
                    kind={"event"}
                    items={[selected]}
                    selectedId={selected.id}
                    onSelect={select}
                  ></CommunityMap>
                  </>)}
                  {selected.imported && <ImportedFooter event={selected} />}
                  {!selected.listingSource ? <><h3 className={["sc-eventspage"].filter(Boolean).join(" ")}>
                    {t("events.knownGoing")}
                  </h3>
                  <div
                    className={["sc-eventspage", "people"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {familiar.length ? (
                      familiar.map((id, __index) => (
                        <Fragment key={__index}>
                          <a
                            href={sectionHref("people", {
                              query: { person: id, panel: `profile:${id}` },
                            })}
                            onClick={(e) => {
                              if (panel) {
                                e.preventDefault();
                                openPanel({ kind: "profile", id });
                              }
                            }}
                            className={["sc-eventspage"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            <img
                              src={avatarSrc(personById(id))}
                              alt={""}
                              className={["sc-eventspage"]
                                .filter(Boolean)
                                .join(" ")}
                            />
                            <span
                              className={["sc-eventspage"]
                                .filter(Boolean)
                                .join(" ")}
                            >
                              {personById(id).name}
                            </span>
                          </a>
                        </Fragment>
                      ))
                    ) : (
                      <>
                        <p
                          className={["sc-eventspage", "muted"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {selected.rsvp ? t("events.noConnectionsGoing") : t("events.noFamiliarFaces")}
                        </p>
                      </>
                    )}
                  </div></> : null}
                  {!fillerSelected && (selected.rsvp || selected.body || !sample) ? (
                    <EventActions event={selected} disabled={sample} onDeleted={() => select("")} />
                  ) : null}
                  {!fillerSelected && <div className="catalog-removal-footer"><CatalogRemoval key={selected.id} target={{ kind: "event", id: selected.id }} /></div>}
                </div>
              </div>
            </article>
          </>
        ) : mineView ? (
          <section className="section-body section-card-width sc-eventspage my-events" data-section="events"
            aria-labelledby="my-events-title" data-testid="my-events">
            <button type="button" onClick={() => showMine(false)} aria-label={t("events.backTo", { label: t("common.events") })}
              className="sc-eventspage back">
              <Icon name={"memberBack"} width={14} height={24}></Icon>
              {t("common.events")}
            </button>
            <SectionHeader glyph="events" level={2} id="my-events-title">{t("events.myEvents")}</SectionHeader>
            <EventTimeSwitch value={state.time} onChange={(time) => (state.time = time)} />
            {myEvents.length ? (
              <CardList className="sc-eventspage">
                {myEvents.map((item) => (
                  <GatheringCard key={item.id} kind="event" item={item} query="" compact={inShell && !!panels.selected}
                    onOpen={() => select(item.id)} />
                ))}
              </CardList>
            ) : (
              <p className="sc-eventspage empty">{state.time === "past" ? t("events.emptyPastOwn") : t("events.emptyUpcomingOwn")}</p>
            )}
          </section>
        ) : (
          <>
            {REFINED && profileView ? allItems.length > 0 ?
              <SectionFilter filterId={filterId} query={query} label={t("events.profileViews")} few={allItems.length < FILTER_FROM} map={{ on: mapExpanded, set: expandMap }} /> : null
            : profileView && allItems.length > 0 ? (
              <div className="profile-view-controls" role="group" aria-label={t("events.profileViews")}>
                <ViewControls filterId={filterId} search={query} mapOn={mapExpanded}
                  onMap={() => expandMap(!mapExpanded)} />
              </div>
            ) : null}
            {profile && profile.items.length > 0 ? (
              <EventTimeSwitch value={state.time} onChange={(time) => { state.time = time; state.locationFilter = undefined; }} />
            ) : null}
            <SectionOverview
              section="events"
              inProfile={inProfile}
              expanded={mapExpanded}
              onCollapse={() => expandMap(false)}
              locationFilter={state.locationFilter && { name: state.locationFilter.name, clear: () => { state.locationFilter = undefined; } }}
              listLabel={profile ? t("events.profileEvents") : t("events.communityEvents")}
              listClassName="sc-eventspage list section-card-width"
              map={!inProfile || allItems.length > 0 ? (
                <CommunityMap
                  kind={"event"}
                  items={mapItems}
                  selectedId={openId}
                  onSelect={select}
                  onOpenCluster={members => {
                    state.locationFilter = mapLocationFilter(members.map(item => item.id),
                      members.map(item => "venue" in item && !item.addressHidden ? item.venue || item.address : undefined));
                    expandMap(false);
                  }}
                  expanded={mapExpanded}
                  onExpand={() => expandMap(true)}
                ></CommunityMap>
              ) : null}
            >
              <h1
                className={["sc-eventspage", "sr-only"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {t("common.events")}
              </h1>
              {REFINED && (!inProfile || allItems.length > 0) ? <EventFilterSheet count={listItems.length} filter={filters.filter} onFilter={(value) => { filters.filter = value; }}
                interests={state.interests} onInterests={(value) => { state.interests = value; }} options={interestOptions(allItems.map((item) => item.interests), mine)} mine={mine}
                value={state.narrowing} onChange={(value) => { state.narrowing = value; }}
                local={profileView ? { id: filterId, query, onSearch: (value) => { profileView.query = value; }, sort, onSort: (value) => { profileView.sort = value; } } : undefined}
                onMap={() => expandMap(true)} /> : null}
              {!REFINED && (!inProfile || allItems.length > 0) && <FilterPanel
                section="events"
                count={listItems.length}
                local={profileView ? {
                  id: filterId,
                  query,
                  onSearch: (value) => { profileView.query = value; },
                  sort,
                  onSort: (value) => { profileView.sort = value; },
                } : undefined}
                active={filters.filter !== "all" || state.interests.length > 0}
                activeCount={Number(filters.filter !== "all") + state.interests.length}
                onReset={() => { filters.filter = "all"; state.interests = []; }}
              >
                  <div
                    aria-label={t("events.filterEvents")}
                    className={["sc-eventspage", "filters"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    <button
                      aria-pressed={filters.filter === "all"}
                      onClick={() => (filters.filter = "all")}
                      className={[
                        "sc-eventspage",
                        filters.filter === "all" ? "active" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("events.allEvents")}
                    </button>
                    <button
                      aria-pressed={filters.filter === "going"}
                      onClick={() => (filters.filter = "going")}
                      className={[
                        "sc-eventspage",
                        filters.filter === "going" ? "active" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("events.filterGoing")}
                    </button>
                    <button
                      aria-pressed={filters.filter === "interested"}
                      onClick={() => (filters.filter = "interested")}
                      className={["sc-eventspage", filters.filter === "interested" ? "active" : ""].filter(Boolean).join(" ")}
                    >
                      {t("events.rsvpInterested")}
                    </button>
                  </div>
                  <InterestFilter options={interestOptions(allItems.map((item) => item.interests), mine)} selected={state.interests}
                    mine={mine} onChange={(selected) => (state.interests = selected)} />
                </FilterPanel>}
              {!state.locationFilter && !inProfile && !sample ? <ItemNotices onOpen={select} /> : null}
              {!state.locationFilter && !inProfile ? <ConferenceChanges onOpen={select} /> : null}
              <SectionList
                section="events"
                idPrefix={profile ? filterId : undefined}
                groups={groups}
                empty={
                  <p className={["sc-eventspage", "empty"].filter(Boolean).join(" ")}>
                    {pastProfile && !query.trim() && filters.filter === "all"
                      ? profile?.own ? t("events.emptyPastOwn") : t("events.emptyPast")
                      : gatheringEmptyText("event", { search: query, filter: filters.filter, interests: state.interests, nothingText: profile?.empty, narrowed })}
                  </p>
                }
              >
                {(group) => (
                  <CardList className="sc-eventspage">
                    {group.items.map((item) => (
                      <GatheringCard
                        dummy={!!item.dummy}
                        key={item.id}
                        kind={"event"}
                        item={item}
                        query={query}
                        compact={inProfile || (inShell && !!panels.selected)}
                        onOpen={() => select(item.id)}
                      ></GatheringCard>
                    ))}
                    {group.key === mineGroup.at(-1)?.key && (
                      <button type="button" className="button outline show-all-upcoming" data-testid="events-show-all"
                        onClick={() => showMine(true)}>
                        {t("events.showAll", { count: upcoming.length })}
                      </button>
                    )}
                  </CardList>
                )}
              </SectionList>
            </SectionOverview>
          </>
        )}
      </div>
    </>
  );
}
