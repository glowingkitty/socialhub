import CatalogRemoval from "#lib/components/CatalogRemoval";
import EventComposer from "#lib/components/EventComposer";
import SectionHeader from "#lib/components/SectionHeader";
import SpaceExplainer from "#lib/components/SpaceExplainer";
import { peopleMetHere } from "#lib/people-met-here";
import { meetingDetail } from "#lib/meeting-date";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import SpacePhotos from "#lib/components/SpacePhotos";
import SpaceComposer from "#lib/components/SpaceComposer";
import { communityPlaces } from "#lib/community-places";
import GatheringShare from "#lib/components/GatheringShare";
import DummyLabel, { DummyHint } from "#lib/components/DummyLabel";
import { useGuestAccount } from "#lib/backend/guest";
import { me as sampleMe } from "#lib/fixtures";
import { FILLER_HINT, fillerGroups, fillerSpaces, withFiller } from "#lib/demo-filler";
import { Highlight } from "#lib/search";
import { matchesGathering, matchesSearch } from "#lib/search-text";
import { backend, REAL_BACKEND } from "#lib/backend";
import { notify } from "#lib/demo";
import FilterPanel from "#lib/components/FilterPanel";
import InterestFilter from "#lib/components/InterestFilter";
import InterestChips from "#lib/components/InterestChips";
import SpaceCommunities from "#lib/components/SpaceCommunities";
import GatheringAction from "#lib/components/GatheringAction";
import ProfileSections from "#lib/components/ProfileSections";
import Lucide from "#lib/components/Lucide";
import { REFINED } from "#lib/refined";
import { SpaceFilterSheet } from "#lib/components/GatheringFilterSheet";
import { isOpenNow, noSpaceNarrowing, spaceNarrowingCount, withinDistance } from "#lib/gathering-filters";
import { matchesSpaceTypes } from "#lib/space-types";
import SpaceOpen, { type SpaceSection } from "#lib/components/SpaceOpen";
import { goto } from "#lib/router";
import { SECTION_ICONS } from "#lib/refined-icons";
import { listingAttribution } from "#lib/listing-attribution";
import NavigateAction from "#lib/components/NavigateAction";
import { t, useLanguage } from "#lib/i18n";
import { interestOptions, matchesInterests, ownMatchKeys } from "#lib/interests";
import {
  Fragment,
  useEffect,
  useState,
  useLayoutEffect,
  type ReactNode,
  type FormEvent,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import {
  useMutableState,
  useMount,
  useUnmount,
  untrack,
} from "./page-state";
import "./SpacesPage.css";
import Icon from "#lib/components/Icon";
import PaneClose from "#lib/components/PaneClose";
import { sectionHref } from "#lib/navigation";
import GatheringUnavailable from "#lib/components/GatheringUnavailable";
import { panels, openPanel, closePanel } from "#lib/panels";
import { demo, ui, personById, saveDemo } from "#lib/demo";
import { saveSpace } from "#lib/space-save";
import GatheringCard from "#lib/components/GatheringCard";
import CommunityMap from "#lib/components/CommunityMap";
import { floating, setMapView, sortOf } from "#lib/floating";
import SectionOverview, { mapLocationFilter, type MapLocationFilter } from "#lib/components/SectionOverview";
import SectionList from "#lib/components/SectionList";
import { distanceKm, flatList, groupByPlace, mostFriends, type ListGroup } from "#lib/list-groups";
import { shownSpaceCheckins } from "#lib/checkin-state";
import { bySpace } from "#lib/checkins";
import { knownCity } from "#lib/places";
import { savedFirst } from "#lib/joined";
import { gatheringPoint } from "#lib/gathering-geo";
import { circleContext } from "#lib/circles";
import { shownAround } from "#lib/shown-around";
import type { EventItem, SpaceItem } from "#lib/types";
import { avatarSrc, catalogPhotosOff, picturePlaceholder, pictureSrc } from "#lib/media";
import { gatheringEmptyText } from "#lib/empty-states";
import { OfflineBanner } from "../components/OfflineBanner";
import { connectivity, offlineFeed } from "../offline";
interface Props {
  initialSelectedId?: string;
  inShell?: boolean;
  panel?: boolean;
  onClose?: () => void;
  backLabel?: string;
}

export default function SpacesPage({
  initialSelectedId,
  inShell = false,
  panel = false,
  onClose,
  backLabel,
}: Props) {
  useStore();
  useLanguage();
  backLabel ??= t("common.spaces");
  const sample = !!useGuestAccount();
  // The live catalog is public. Filler is only used in demo mode.
  const allItems = REAL_BACKEND ? demo.spaces.filter(space => space.live === true) : withFiller(demo.spaces, fillerSpaces);
  useEffect(() => {
    if (!panel && (!sample || REAL_BACKEND)) void backend().spaces?.refresh().catch((error: Error) => notify(error.message));
  }, [panel, sample]);

  const state = useMutableState(() => ({
    locationFilter: undefined as MapLocationFilter | undefined,
    selectionOverride: null as string | null,
    filter: "all",
    interests: [] as string[],
    narrowing: noSpaceNarrowing,
    editingSpace: null as SpaceItem | null,
    detailTab: (REFINED ? "events" : "about") as "about" | "events" | "communities" | "met" | "people" | "pictures",
    creatingEvent: false,
  }));
  // The shell's map button expands the overview map to full screen (list mode only).
  const mapExpanded = allItems.length > 0 && !!floating.maps.spaces && !panel;
  let selected = allItems.find(
    (item) =>
      item.id ===
      (state.selectionOverride ??
        initialSelectedId ??
        (inShell ? "" : demo.selectedSpace)),
  );

  const selectedEventSpace = state.detailTab === "events" ? selected?.id : undefined;
  const [eventResult, setEventResult] = useState<{ space: string; events?: EventItem[]; error?: string }>();
  useEffect(() => {
    const load = backend().events?.atSpace;
    if (!selectedEventSpace || !load) return;
    let active = true;
    setEventResult({ space: selectedEventSpace });
    void load(selectedEventSpace).then(
      (events) => { if (active) setEventResult({ space: selectedEventSpace, events }); },
      (error: Error) => { if (active) setEventResult({ space: selectedEventSpace, error: error.message }); },
    );
    return () => { active = false; };
  }, [selectedEventSpace, sample]);
  const result = eventResult?.space === selectedEventSpace ? eventResult : undefined;
  const linkedEvents = (REAL_BACKEND ? result?.events ?? [] : demo.events.filter(event => event.spaceId === selected?.id))
    .filter(event => !event.endsAt || Date.parse(event.endsAt) > Date.now())
    .sort((a, b) => Date.parse(a.startsAt ?? "") - Date.parse(b.startsAt ?? ""));

  function openLinkedEvent(event: EventItem) {
    if (!demo.events.some(row => row.id === event.id)) demo.events = [...demo.events, event];
    void openPanel({ kind: "event", id: event.id }, { preserveParent: true });
  }

  const editingSpace = state.editingSpace;
  const fillerSelected = !!selected?.dummy;
  const query = ui.search;
  const mine = ownMatchKeys(demo.me);
  const matchingHosts = selected && query.trim()
    ? [...new Set([selected.host, selected.hostId ? personById(selected.hostId).name : undefined])]
        .filter((host): host is string => !!host && matchesSearch(query, host))
    : [];
  const narrowed = spaceNarrowingCount(state.narrowing) > 0;
  const around = sample ? { city: circleContext(sampleMe).city, point: knownCity(circleContext(sampleMe).city) } : shownAround();
  const cityHere = around.point;
  let items = allItems.filter(
    (item) =>
      (!narrowed || (matchesSpaceTypes(item.category, state.narrowing.types) && (!state.narrowing.open || isOpenNow(item.hours, new Date())) &&
        (!state.narrowing.friends || item.visitors.length > 0) &&
        withinDistance(state.narrowing.distance, cityHere, REAL_BACKEND && !item.dummy && item.latitude === undefined ? undefined : gatheringPoint(item), distanceKm))) &&
      (state.filter === "all" || !item.dummy && item.saved) &&
      matchesInterests(item.interests, state.interests) &&
      matchesGathering(query, item, item.hostId ? personById(item.hostId).name : undefined),
  );

  // The list: nearby first (by city), most friends or A–Z (flat).
  const sort = sortOf("spaces");
  // Friends checked in right now, only where the app shows them too (saved, not muted).
  const hereNow = sort === "friends" ? bySpace(shownSpaceCheckins(allItems)) : undefined;
  const away = (item: SpaceItem) => {
    const point = REAL_BACKEND && !item.dummy && item.latitude === undefined ? undefined : gatheringPoint(item);
    return around.point && point ? distanceKm(around.point, point) : Infinity;
  };
  const here = around.city;
  const group = (list: SpaceItem[], filler: boolean): ListGroup<SpaceItem>[] =>
    sort === "name"
      ? flatList(list, (a, b) => a.title.localeCompare(b.title))
      : sort === "friends"
      ? mostFriends(list, (item) => [hereNow?.get(item.id)?.length ?? 0, item.visitors.length], away)
      : groupByPlace("spaces", list, (item) => (REAL_BACKEND && !filler ? { city: item.city } : { point: gatheringPoint(item) }), here, undefined, undefined, around.point);
  const listItems = state.locationFilter ? items.filter(item => state.locationFilter!.ids.has(item.id)) : items;
  // By distance by default, with saved spaces pinned on top of their city.
  const nearest = (list: SpaceItem[]) => sort !== "nearby" ? list
    : savedFirst(list, around.point, gatheringPoint, distanceKm);
  // The refined list opens with the saved spaces, whatever city they are in.
  const pinned = REFINED && sort === "nearby" && state.filter === "all" && !narrowed && !state.interests.length && !state.locationFilter && !query.trim()
    ? listItems.filter(item => item.saved && !item.dummy) : [];
  const savedGroup: ListGroup<SpaceItem>[] = pinned.length ? [{ key: "saved", heading: { title: t("spaces.saved") }, items: nearest(pinned) }] : [];
  const groups = [...savedGroup, ...group(nearest(listItems.filter(item => !item.dummy && !pinned.includes(item))), false), ...fillerGroups(group(listItems.filter(item => item.dummy), true))];
  // The space open in the side panel stays highlighted on the overview map.
  const openId = panels.selected?.kind === "space" ? panels.selected.id : "";

  function select(id: string) {
    state.detailTab = REFINED ? "events" : "about";
    state.editingSpace = null;
    if (inShell || panel) {
      if (id) openPanel({ kind: "space", id });
      else (onClose || closePanel)();
      return;
    }
    if (initialSelectedId !== undefined) state.selectionOverride = id;
    else demo.selectedSpace = id;
    saveDemo();
  }

  // Opened by id (a chat mention) but not in this account's list: say so instead of a list.
  if (panel && initialSelectedId && !selected)
    return <GatheringUnavailable kind="space" backLabel={backLabel} onBack={onClose || closePanel} />;

  const eventsSection = selected && <div className="sc-spacespage space-linked-events">
                  <SpaceExplainer glyph="events" title={t("spaces.eventsTitle")}
                    action={!selected.dummy && !sample ? <button className="button primary" type="button" onClick={() => { state.creatingEvent = true; }}>
                      <Icon name="add" width={18} height={18} /> {t("spaces.createEventHere")}
                    </button> : undefined}>
                    {t("spaces.eventsExplainer")}
                  </SpaceExplainer>
                  {linkedEvents.map(event => (
                    <GatheringCard key={event.id} kind="event" item={event} compact query=""
                      onOpen={() => openLinkedEvent(event)} />
                  ))}
                  {result?.error && <p role="alert">{result.error}</p>}
                  {!linkedEvents.length && (!REAL_BACKEND || result?.events) && <p>{t("spaces.noLinkedEvents")}</p>}
                </div>;
  const communitiesSection = selected && <SpaceCommunities key={selected.id} space={selected} spaces={allItems}
                  onCreated={({ channelId }) => openPanel({ kind: "chat", id: channelId })} />;
  const dialogs = <>
      {editingSpace && editingSpace.id === selected?.id && (
        <SpaceComposer key={editingSpace.id} space={editingSpace} onClose={() => { state.editingSpace = null; }}
          onSave={async (draft) => { await backend().spaces!.update(editingSpace.id, draft); }} />
      )}
      {state.creatingEvent && selected && (
        <EventComposer spaceId={selected.id} onClose={() => { state.creatingEvent = false; }}
          onSaved={(id) => { state.creatingEvent = false; void openPanel({ kind: "event", id }, { preserveParent: true }); }} />
      )}
  </>;
  if (REFINED && selected) return <>
    {dialogs}
    {connectivity.offline && <OfflineBanner text={offlineFeed()} />}
    <SpaceOpen key={selected.id} space={selected} section={state.detailTab as SpaceSection} onSection={(tab) => { state.detailTab = tab; }}
      events={eventsSection} communities={communitiesSection} metHere={<MetHere space={selected} spaces={allItems} panel={panel} />}
      hosts={matchingHosts} query={query} mine={mine} sample={sample} backLabel={backLabel} onBack={() => select("")}
      onEdit={() => { state.editingSpace = selected!; }}
      onPerson={(id) => panel ? void openPanel({ kind: "profile", id }) : goto(sectionHref("people", { query: { person: id, panel: `profile:${id}` } }))} />
  </>;

  return (
    <>
      {dialogs}
      {connectivity.offline && <OfflineBanner text={offlineFeed()} />}
      <div
        className={[
          "sc-spacespage",
          "gathering-layout",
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
              aria-label={t("spaces.nearby")}
              className={["sc-spacespage", "detail-rail"]
                .filter(Boolean)
                .join(" ")}
            >
              <CommunityMap
                kind={"space"}
                items={items}
                selectedId={selected.id}
                onSelect={select}
              ></CommunityMap>
              <div
                className={["sc-spacespage", "rail-cards"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {items.map((item, __index) => (
                  <Fragment key={__index}>
                    <GatheringCard
                      dummy={!!item.dummy}
                      kind={"space"}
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
              className={["sc-spacespage", "detail"].filter(Boolean).join(" ")}
            >
              <div className="sc-spacespage compact-location">
                <CommunityMap kind="space" items={[selected]} selectedId={selected.id} onSelect={select} />
              </div>
              <button
                onClick={() => select("")}
                aria-label={t("events.backTo", { label: backLabel })}
                className={["sc-spacespage", "back"].filter(Boolean).join(" ")}
              >
                <PaneClose />
                <Icon name={"memberBack"} width={14} height={24}></Icon>
                {backLabel}
              </button>
              <div
                className={["sc-spacespage", "detail-grid"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <div
                  className={["sc-spacespage", "overview"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <SpacePhotos key={selected.id} title={selected.title} photos={catalogPhotosOff ? [] : selected.photos ?? []}
                    fallback={<img
                      src={selected.image ? pictureSrc(`space/${selected.id}`, selected.image) : picturePlaceholder(`space/${selected.id}`)}
                      alt={selected.title}
                      className={["sc-spacespage", "hero"]
                        .filter(Boolean)
                        .join(" ")}
                    />} />
                  <h1 className={["sc-spacespage"].filter(Boolean).join(" ")}>
                    <Highlight text={selected.title} query={query} />
                  </h1>
                  {fillerSelected ? <DummyLabel /> : null}
                  <p className="gathering-subtitle">{[selected.category, selected.city].filter(Boolean).join(" · ")}</p>
                  {!!selected.visitors.length && <div
                    className={["sc-spacespage", "visitors"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {selected.visitors.slice(0, 3).map((id, __index) => (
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
                          className={["sc-spacespage"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          <img
                            src={avatarSrc(personById(id))}
                            alt={personById(id).name}
                            className={["sc-spacespage"]
                              .filter(Boolean)
                              .join(" ")}
                          />
                        </a>
                      </Fragment>
                    ))}
                    <span
                      className={["sc-spacespage"].filter(Boolean).join(" ")}
                    >
                      {selected.visitors.length > 1 ? t("spaces.visitorsMore", { name: personById(selected.visitors[0]).name.split(" ")[0], count: selected.visitors.length - 1 }) : t("spaces.visitorsOne", { name: personById(selected.visitors[0]).name.split(" ")[0] })}
                    </span>
                  </div>}
                  <div className="gathering-action-row">
                    <NavigateAction place={{ name: selected.title, address: selected.address || selected.title,
                      latitude: selected.latitude, longitude: selected.longitude }} />
                    <GatheringAction icon="bookmark" label={selected.saved ? t("spaces.saved") : t("spaces.save")}
                      aria-pressed={selected.saved} disabled={sample || fillerSelected} onClick={() => saveSpace(selected!)} />
                    {!selected.dummy && <GatheringShare kind="space" id={selected.id} round />}
                    {selected.website && <GatheringAction icon="audience" label={t("spaces.website")} href={selected.website} />}
                    {selected.own && !sample && <GatheringAction icon="edit" label={t("spaces.editSpace")}
                      onClick={() => { state.editingSpace = selected!; }} />}
                  </div>
                  {fillerSelected ? <DummyHint>{FILLER_HINT.space}</DummyHint> : null}
                </div>
                <div className="gathering-sections">
                <ProfileSections key={selected.id} fitTabs tabs={["about", "events", "communities", "met"]} selected={state.detailTab}
                  label={t("common.spaces")}
                  icon={REFINED ? (tab) => <Lucide name={SECTION_ICONS[tab] ?? "sparkles"} size={24} stroke={2.2} /> : undefined}
                  title={tab => tab === "about" ? t("spaces.tabAbout") : tab === "events" ? t("common.events") : tab === "met" ? t("spaces.tabMet") : t("groups.communityTab")}
                  select={tab => { state.detailTab = tab as typeof state.detailTab; }}>
                  {tab => <>
                {tab === "communities" && communitiesSection}
                {tab === "met" && <MetHere space={selected} spaces={allItems} panel={panel} />}
                {tab === "events" && eventsSection}
                {tab === "about" &&
                <div
                  className={["sc-spacespage", "information"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <p className={["sc-spacespage"].filter(Boolean).join(" ")}>
                    <Highlight text={selected.description} query={query} />
                  </p>
                  <InterestChips items={(selected.interests ?? []).map((key) => ({ key, private: false }))} mine={mine} />
                  {selected.listingSource && <p className="gathering-source">
                    <a href={selected.listingSource.url} target="_blank" rel="noopener noreferrer nofollow">
                      {selected.listingSource.name}
                    </a>
                    {listingAttribution(selected.listingSource) && <> · {listingAttribution(selected.listingSource)}</>}
                  </p>}
                  {matchingHosts.map((host) => <p key={host}><Highlight text={host} query={query} /></p>)}
                  <div
                    className={["sc-spacespage", "location"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    <span
                      className={["sc-spacespage", "eyebrow"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("spaces.comeSayHello")}
                    </span>
                    <h2 className={["sc-spacespage"].filter(Boolean).join(" ")}>
                      <Highlight text={selected.category} query={query} />
                    </h2>
                    {communityPlaces(selected).map(place =>
                      <p key={place.id}><Highlight text={place.address} query={query} /></p>)}
                    {query.trim() && selected.city && matchesSearch(query, selected.city) && !matchesSearch(query, selected.address) ? (
                      <p><Highlight text={selected.city} query={query} /></p>
                    ) : null}
                    <p className={["sc-spacespage"].filter(Boolean).join(" ")}>
                      {selected.hours}
                    </p>
                    <small
                      className={["sc-spacespage"].filter(Boolean).join(" ")}
                    >
                      {selected.distance}
                    </small>
                  </div>
                  <div
                    className={["sc-spacespage"].filter(Boolean).join(" ")}
                  >
                    <CommunityMap
                      kind={"space"}
                      items={[selected]}
                      selectedId={selected.id}
                      onSelect={select}
                    ></CommunityMap>
                  </div>
                  <SectionHeader glyph="mutual">{t("spaces.familiarFaces")}</SectionHeader>
                  <div
                    className={["sc-spacespage", "people"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {selected.visitors.length ? (
                      selected.visitors.map((id, __index) => (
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
                            className={["sc-spacespage"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            <img
                              src={avatarSrc(personById(id))}
                              alt={""}
                              className={["sc-spacespage"]
                                .filter(Boolean)
                                .join(" ")}
                            />
                            <span
                              className={["sc-spacespage"]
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
                          className={["sc-spacespage", "muted"]
                            .filter(Boolean)
                            .join(" ")}
                        >
                          {t("spaces.noFamiliarVisits")}
                        </p>
                      </>
                    )}
                  </div>
                  {!selected.dummy && <div className="catalog-removal-footer"><CatalogRemoval key={selected.id} target={{ kind: "space", id: selected.id }} /></div>}
                </div>}
                  </>}
                </ProfileSections>
                </div>
              </div>
            </article>
          </>
        ) : (
          <>
            <SectionOverview
              section="spaces"
              expanded={mapExpanded}
              onCollapse={() => setMapView("spaces", false)}
              locationFilter={state.locationFilter && { name: state.locationFilter.name, clear: () => { state.locationFilter = undefined; } }}
              listLabel={t("spaces.communitySpaces")}
              listClassName="sc-spacespage list section-card-width"
              map={(
                <CommunityMap
                  kind={"space"}
                  items={items}
                  selectedId={openId}
                  onSelect={select}
                  onOpenCluster={members => {
                    state.locationFilter = mapLocationFilter(members.map(item => item.id), members.map(item => item.address));
                    setMapView("spaces", false);
                  }}
                  expanded={mapExpanded}
                  onExpand={() => setMapView("spaces", true)}
                ></CommunityMap>
              )}
            >
              <h1
                className={["sc-spacespage", "sr-only"]
                  .filter(Boolean)
                  .join(" ")}
              >
                {t("common.spaces")}
              </h1>
              {REFINED ? <SpaceFilterSheet count={listItems.length} filter={state.filter} onFilter={(value) => { state.filter = value as typeof state.filter; }}
                interests={state.interests} onInterests={(value) => { state.interests = value; }} options={interestOptions(allItems.map((item) => item.interests), mine)} mine={mine}
                value={state.narrowing} onChange={(value) => { state.narrowing = value; }} /> : <FilterPanel section="spaces" count={listItems.length} active={state.filter !== "all" || state.interests.length > 0} activeCount={Number(state.filter !== "all") + state.interests.length} onReset={() => { state.filter = "all"; state.interests = []; }}>
                  <div
                    aria-label={t("spaces.filterSpaces")}
                    className={["sc-spacespage", "filters"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    <button
                      aria-pressed={state.filter === "all"}
                      onClick={() => (state.filter = "all")}
                      className={[
                        "sc-spacespage",
                        state.filter === "all" ? "active" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("spaces.allSpaces")}
                    </button>
                    <button
                      aria-pressed={state.filter === "saved"}
                      onClick={() => (state.filter = "saved")}
                      className={[
                        "sc-spacespage",
                        state.filter === "saved" ? "active" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("spaces.filterSaved")}
                    </button>
                  </div>
                  <InterestFilter options={interestOptions(allItems.map((item) => item.interests), mine)} selected={state.interests}
                    mine={mine} onChange={(selected) => (state.interests = selected)} />
                </FilterPanel>}
              <SectionList
                section="spaces"
                groups={groups}
                empty={
                  <p className={["sc-spacespage", "empty"].filter(Boolean).join(" ")}>
                    {gatheringEmptyText("space", { search: query, filter: state.filter, interests: state.interests, narrowed })}
                  </p>
                }
              >
                {(group) => (
                  <div className="sc-spacespage cards collection-card-list">
                    {group.items.map((item) => (
                      <GatheringCard
                        dummy={!!item.dummy}
                        key={item.id}
                        kind={"space"}
                        item={item}
                        query={query}
                        compact={inShell && !!panels.selected}
                        onOpen={() => select(item.id)}
                      ></GatheringCard>
                    ))}
                  </div>
                )}
              </SectionList>
            </SectionOverview>
          </>
        )}
      </div>
    </>
  );
}

/** People you met at this space: computed on this device from your own meeting records, shown only to you. */
function MetHere({ space, spaces, panel }: { space: SpaceItem; spaces: SpaceItem[]; panel: boolean }) {
  useStore();
  const entries = peopleMetHere({ space, spaces, events: demo.events, people: REAL_BACKEND ? demo.people.filter((person) => person.id.startsWith("acct:")) : demo.people, contacts: demo.contacts });
  return (
    <section className="space-met-here" data-component="SpaceMetHere">
      <SectionHeader glyph="met">{t("spaces.metTitle")}</SectionHeader>
      <p className="space-met-note">{entries.length ? t("spaces.metNote") : t("spaces.metEmpty")}</p>
      {entries.length > 0 && <ul className="space-met-list">
        {entries.map((entry) => {
          const person = entry.kind === "person" ? personById(entry.id) : undefined;
          const target = entry.kind === "person" ? `profile:${entry.id}` : `contact:${entry.id}`;
          const when = meetingDetail(entry.date);
          return <li key={`${entry.kind}:${entry.id}`}>
            <a href={sectionHref("people", { query: entry.kind === "person" ? { person: entry.id, panel: target } : { panel: target } })}
              onClick={(event) => {
                event.preventDefault();
                void openPanel(entry.kind === "person" ? { kind: "profile", id: entry.id } : { kind: "contact", id: entry.id }, { preserveParent: true });
              }}>
              <img src={person ? avatarSrc(person) : generatedAvatarSrc(entry.id)} alt="" />
              <span className="space-met-name">{entry.name}</span>
              {when && <time className="space-met-when" dateTime={entry.date}>{when}</time>}
            </a>
          </li>;
        })}
      </ul>}
    </section>
  );
}
