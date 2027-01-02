import { sectionHasItems } from "#lib/section-items";
import AudienceIcon from "#lib/components/AudienceIcon";
import { matchesSearch } from "#lib/search-text";
import { notify } from "#lib/demo";
import { me as sampleMe, people as samplePeople } from "#lib/fixtures";
import type { Person } from "#lib/types";
import FilterPanel from "#lib/components/FilterPanel";
import { backend, REAL_BACKEND } from "#lib/backend";
import PeopleRequests from "#lib/components/PeopleRequests";
import PeopleCheckins from "#lib/components/PeopleCheckins";
import DirectoryMore from "#lib/components/DirectoryMore";
import { directory, directoryAccountId, directoryPeople, loadDirectory, nearOf, ownPublic, publicDirectoryFetch, type DirectoryMode } from "#lib/public-directory";
import { social, type PendingRequest } from "#lib/social";
import { acceptDemoRequest, demoRequests, rejectDemoRequest } from "#lib/demo-requests";
import { handOverAccepted } from "#lib/accepted-contact";
import { errorCode, friendlyError } from "#lib/backend/errors";
import MapBoundary from "#lib/components/MapBoundary";
import LayoutMotion from '#lib/LayoutMotion';
import {
  Fragment,
  useState,
  useEffect,
  useLayoutEffect,
  useRef,
  type ReactNode,
  type FormEvent,
} from "react";
import { useStore } from "#lib/store";
import { useAction } from "#lib/react-utils";
import Modal from "#lib/Modal";
import {
  usePaneMotion,
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "./page-state";
import "./PeoplePage.css";
import { captureLayoutMotion } from "#lib/layout-motion";
import { openPanel } from "#lib/panels";
import { goto, usePage } from "#lib/router";
import { scannedPeerOf, unsentTo } from "#lib/scan-chats";
import { currentSection, sectionHref } from "#lib/navigation";
import { demoSettings } from "#lib/demo-settings";
import { isPopulationPersonId } from "#lib/population";
import { populationPeople } from "#lib/population-state";
import { demo, ui } from "#lib/demo";
import {
  circleContext,
  orderPeople,
  relationMatches,
  type CircleFilter,
} from "#lib/circles";
import { groupByCircles, relationOf } from "#lib/circle-order";
import { asDemoFiller, FILLER_MIXED, fillerGroups, isDemoFiller } from "#lib/demo-filler";
import { isProfileLink, privateRecordFor } from "#lib/private-messengers";
import { peopleDensityEvent } from "#lib/pinch-navigation";
import ProfileCard from "#lib/components/ProfileCard";
import { contactCards, contactPerson, CONTACT_PREFIX, importedWithoutMeeting } from "#lib/contact-cards";
import { contactCities } from "#lib/contact-cards";
import ProfilePage from "./ProfilePage";
import { loadLayers, mapPins, pinKinds, saveLayers, type MapLayers } from "#lib/people-map";
import PeopleMapLegend from "#lib/components/PeopleMapLegend";
import { knownCity } from "#lib/places";
import SectionList from "#lib/components/SectionList";
import SectionOverview, { mapLocationFilter, type MapLocationFilter } from "#lib/components/SectionOverview";
import { flatList, type ListGroup } from "#lib/list-groups";
import { filterPanelId, floating, setMapView, sortOf } from "#lib/floating";
import PeopleFilterSheet from "#lib/components/PeopleFilterSheet";
import { REFINED } from "#lib/refined";
import PeopleFilterFields from "#lib/components/PeopleFilterFields";
import PeopleFilterSetup, { type SetupField } from "#lib/components/PeopleFilterSetup";
import {
  activePeopleFilters, allowedProfile, emptyPeopleFilters, loadPeopleFilters, matchesPeopleFilters,
  peopleFilterCount, storePeopleFilters,
} from "#lib/people-filters";
import InterestFilter from "#lib/components/InterestFilter";
import { bySharedInterests, interestKeysOf, interestLabel, interestOptions, matchesInterests, ownInterests, ownMatchKeys, sharedCount } from "#lib/interests";

// Leaflet loads only when the map view is first shown.
import PeopleMap from "#lib/components/PeopleMap";
import { translateCircleGroup } from "#lib/components/PeopleGroup";
import { homeOf, nearby, peopleDefaultGroups, whereaboutsOf } from "#lib/people-order";
import { countVisit, discovery, enterPeople, freshenNewPeople, openDiscovery, recordEngaged, recordShown, setTip, shownNewPeople, tipVisible } from "#lib/people-discovery";
import PeopleFilterTip from "#lib/components/PeopleFilterTip";
import PeopleLocation from "#lib/components/PeopleLocation";
import { locatedMe } from "#lib/own-location";
import { t } from "#lib/i18n";
import { goingPeople } from "#lib/event-people";
import { backfillMetLinks } from "#lib/met-context";
interface Props {
  view?: "nearby" | "travel";
  inShell?: boolean;
  guestPreview?: {
    people: Person[];
    unavailable: boolean;
  };
}

export default function PeoplePage({
  view = "nearby",
  inShell = false,
  guestPreview,
}: Props) {
  useStore();
  const page = usePage();
  const [compact, setCompact] = useState(false);
  const gridSurface = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const node = gridSurface.current!;
    const density = (event: Event) => setCompact((event as CustomEvent<boolean>).detail);
    node.addEventListener(peopleDensityEvent, density);
    return () => node.removeEventListener(peopleDensityEvent, density);
  }, []);
  const [mapLayers, setMapLayersState] = useState<MapLayers>(loadLayers);
  const setMapLayers = (layers: MapLayers) => {
    setMapLayersState(layers);
    saveLayers(layers);
  };
  const paneMotion = usePaneMotion();
  const state = useMutableState(() => ({
    locationFilter: undefined as MapLocationFilter | undefined,
    localSelection: null as string | null,
  }));
  const [savedFilters, setSavedFilters] = useState(loadPeopleFilters);
  const [setup, setSetup] = useState<SetupField | null>(null);
  const changeFilters = (filters: typeof savedFilters) => {
    setSavedFilters(filters);
    storePeopleFilters(filters);
  };
  // The map button lives in the app shell (always mounted); the choice is shared state.
  const inAddContact = currentSection(page.url.hash) === "add_contact";
  const mapOn = !inAddContact && (guestPreview || FILLER_MIXED || sectionHasItems("people")) && !!floating.maps.people;
  // Grid ↔ full map: the shell's map button (SectionOverview, no mini map for People).
  const refs = useRef({
    layoutNode: undefined as HTMLElement | undefined,
    previousOpen: undefined as boolean | undefined,
  }).current;
  let selected = inShell
    ? ""
    : (state.localSelection ?? page.url.searchParams.get("person") ?? "");


  useEffect(() => {
    // Offline the banner already says so; otherwise a readable message, never a raw error code.
    void backend()
      .refreshPeople?.()
      .catch((error: Error) => {
        if (!navigator.onLine || errorCode(error).includes("transport_failed")) return;
        notify(friendlyError(error));
      });
  }, []);
  // Met places that are clearly one of SocialHub's spaces get that link stored once (met-default.ts).
  useEffect(() => {
    if (!guestPreview && demo.spaces.length && demo.contacts.length) void backfillMetLinks();
  }, [guestPreview, demo.spaces.length, demo.contacts.length]);
  // Impressions of this device (people-discovery.ts): sealed here, never sent. Not for guests.
  const discoveryAccount = directoryAccountId() ?? "local";
  useEffect(() => {
    if (!guestPreview) void openDiscovery(discoveryAccount);
  }, [discoveryAccount, guestPreview]);
  // Idempotent: the visit goes on, or a new one starts after People was out of sight for a while.
  const visit = !guestPreview && discovery.ready ? enterPeople() : null;
  useEffect(() => () => { enterPeople(); }, []);
  // Opening the filters at any time means they found the button: no tip needed.
  const filtersOpen = !!floating.filters[filterPanelId("people")]?.open;
  useEffect(() => {
    if (filtersOpen && !guestPreview) setTip("dismissed");
  }, [filtersOpen, guestPreview]);
  const connections = backend().connectionCodes;
  const incomingRequests = REAL_BACKEND ? social.incoming : demoRequests();
  /** "We've met": connect (the same key exchange as a QR scan), then "where you met". */
  async function acceptRequest(request: PendingRequest) {
    if (REAL_BACKEND) await connections!.accept(request.id).catch((error) => { throw new Error(friendlyError(error)); });
    else acceptDemoRequest(request.id);
    handOverAccepted({ personId: request.personId, name: request.name, photo: request.photo });
    void goto(sectionHref("add_contact", { preservePanel: false, query: { requests: null } }));
  }
  /** Silent: nothing is sent to them; Settings lists it to undo. */
  async function rejectRequest(request: PendingRequest) {
    if (REAL_BACKEND) await backend().invites!.reject(request.id).catch((error) => { throw new Error(friendlyError(error)); });
    else rejectDemoRequest(request.id);
  }

  // The real build lists synchronized contacts and accepted account connections.
  // Demo filler (demo-filler.ts) follows them in its own trailing groups, for guests and
  // accounts alike.
  const availablePeople = guestPreview
    ? []
    : REAL_BACKEND
      ? demo.people.filter((person) => person.id.startsWith("acct:") && (person.connected || person.following))
      : populationPeople(demo.people, demoSettings.nearbyPeople);
  // Your saved "shown around" city (lib/own-location.ts) is where the order starts.
  const viewer = guestPreview ? sampleMe : locatedMe(demo.me);
  const context = circleContext(viewer);
  const where = whereaboutsOf(viewer, context.city);
  // Guests and visitors read the public endpoint; accounts go through the core (which also hides
  // blocks and themselves). The fixture demo has only its sample people.
  const directoryMode: DirectoryMode | null = guestPreview ? (REAL_BACKEND ? "public" : null) : REAL_BACKEND && backend().directory ? "account" : null;
  // Sample profiles are for guests and the demo; a signed-in account never sees them.
  const showFiller = !!guestPreview || (FILLER_MIXED && directoryMode !== "account");
  const fillerPool = showFiller ? asDemoFiller(populationPeople(samplePeople, demoSettings.nearbyPeople)) : [];
  const near = nearOf(context.city, directoryMode === "account" ? ownPublic.point : null);
  const fetchDirectory = directoryMode === "account" ? backend().directory!.page : publicDirectoryFetch;
  useEffect(() => {
    if (directoryMode) void loadDirectory(fetchDirectory, directoryMode, near);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [directoryMode, near]);
  // Your interests (public and private), compared with others' on this device only.
  const mine = ownMatchKeys(demo.me);
  const myProfile = allowedProfile(demo.me, true);
  const activeFilters = activePeopleFilters(savedFilters, myProfile, mine.size > 0);
  const filterCount = peopleFilterCount(activeFilters);
  const sharedEvents = new Set(demo.events.flatMap((event) => {
    if (event.live) return event.going ? goingPeople(event) : [];
    return event.going ? event.attendees : [];
  }));
  const sharedCommunities = new Set([
    ...demo.conversations.flatMap((chat) => chat.community ? chat.personIds : []),
    ...demo.spaces.flatMap((space) => space.saved ? space.visitors : []),
  ]);
  const onlineContacts = new Set(demo.conversations.flatMap((chat) => {
    if (chat.group || chat.personIds.length !== 1) return [];
    const peer = chat.personIds[0];
    const authors = new Set(chat.messages.filter((message) => !message.system).map(({ authorId }) => authorId));
    return authors.has(demo.me.id) && authors.has(peer) ? [peer] : [];
  }));
  const metInPerson = (person: Person) => person.connected && person.meetingKind !== "online" && !isDemoFiller(person);
  const meetingOf = (person: Person) => {
    const record = person.id.startsWith(CONTACT_PREFIX)
      ? demo.contacts.find(({ id }) => person.id === CONTACT_PREFIX + id)
      : privateRecordFor(person.id, demo.contacts);
    const meeting = record?.meetingPlace ?? person.meetingPlace;
    if (meeting?.name.trim().toLowerCase() === "online") return "online";
    return person.meetingKind ?? (metInPerson(person) || meeting ? "inPerson" : onlineContacts.has(person.id) ? "online" : undefined);
  };
  const advancedMatch = (person: Person) => matchesPeopleFilters(activeFilters, myProfile,
    allowedProfile(person, metInPerson(person) && meetingOf(person) !== "online"), {
      sharedEvent: sharedEvents.has(person.id), sharedCommunity: sharedCommunities.has(person.id),
      meeting: meetingOf(person),
    });


  const privateAllowed = (person: Person) => metInPerson(person) && meetingOf(person) !== "online";
  const personMatches = (person: Person) =>
    advancedMatch(person) &&
    matchesInterests(interestKeysOf(person, privateAllowed(person)), activeFilters.interests) &&
    matchesSearch(ui.search, person.name, person.handle, person.tagline, person.homeCity ?? person.location,
      person.connected ? person.currentCity ?? undefined : undefined, person.country,
      mine.size ? interestKeysOf(person, privateAllowed(person)).map(interestLabel).join(" ") : "");
  const matches = availablePeople.filter((person) => relationMatches(person, activeFilters.relation) && personMatches(person));
  // Filler has no relationship with anyone: it shows under Nearby and Discover only.
  const fillerMatches = activeFilters.relation === "all" || activeFilters.relation === "discover" ? fillerPool.filter(personMatches) : [];

  // Imported contacts appear in All until a meeting is recorded.
  const contactsShown =
    (activeFilters.relation === "all" || activeFilters.relation === "met" || activeFilters.relation === "connections" || (REAL_BACKEND && activeFilters.relation === "close")) && !activeFilters.interests.length;
  // Private records linked to a SocialHub profile show on that person, not as their own card.
  const ownContacts = demo.contacts.filter((contact) => scannedPeerOf(contact) || !isProfileLink(contact, demo.people));
  // Just scanned: their card, with what is still to do, stands for them also when they are listed publicly.
  const scannedIds = demo.contacts.flatMap((contact) => scannedPeerOf(contact) ?? []);
  const savedContacts = REAL_BACKEND && activeFilters.relation === "close"
    ? ownContacts.filter((contact) => contact.closeFriend)
    : ownContacts;
  const query = ui.search.trim();
  const contactMatches = contactsShown
    ? savedContacts.filter((contact) => {
        if (activeFilters.relation !== "all" && activeFilters.relation !== "connections" && importedWithoutMeeting(contact)) return false;
        const { home, met } = contactCities(contact);
        return advancedMatch(contactPerson(contact)) && matchesSearch(query, contactPerson(contact).name, home.join(" "), met ?? undefined, contact.meetingPlace?.name);
      })
    : [];

  // Real connections (saved contacts and accepted guest connections) and public profiles join
  // the same list; the shared circle order (lib/circle-order.ts) puts them in place.
  const guestContacts = guestPreview ? [
    ...contactMatches.map(contactPerson),
    // Guests' accepted connections (names exchanged end-to-end) sit with their contacts.
    ...demo.people.filter((person) => person.id.startsWith("acct:") && person.connected && relationMatches(person, activeFilters.relation) && personMatches(person)),
  ] : [];
  const searching = activeFilters.relation === "discover" || !!query;
  const own = [
    ...(guestPreview ? guestContacts : contactCards(contactMatches)),
    ...orderPeople(matches),
  ];
  // Every signed-up account with a public profile (docs/specs/message-requests.md): after your
  // own circles, nearest city first (the server's order), before any dummy profile.
  const publicProfiles = directoryMode && (activeFilters.relation === "all" || activeFilters.relation === "discover")
    ? directoryPeople(new Set([...own.map(({ id }) => id), ...scannedIds])).filter((person) => personMatches(person))
    : [];
  const shown = [...own, ...publicProfiles];
  // Dummy profiles come only after every real one: once the directory has no more pages.
  const directoryDone = !directoryMode || directory.next === null || directory.failed;
  const filler = directoryDone ? orderPeople(fillerMatches) : [];

  // The list: nearby first (widening circles a–e), A–Z (flat), or search results; the filler
  // always after every real group.
  const sort = sortOf("people");
  const byName = (a: Person, b: Person) => a.name.localeCompare(b.name);
  // Just scanned and not connected yet (owner, 1 Jan 2027): first, until the first message connects you.
  const scannedOf = (person: Person) => person.id.startsWith(CONTACT_PREFIX)
    ? scannedPeerOf(demo.contacts.find(({ id }) => person.id === CONTACT_PREFIX + id)) : undefined;
  const justScanned = searching || filterCount ? [] : shown.filter(scannedOf);
  const nearbyGroups = () => {
    const groups = groupByCircles("people", shown.filter((person) => !justScanned.includes(person)), (person) => person, context.city).map(translateCircleGroup).map((group) => ({
      ...group,
      items: bySharedInterests(group.items, (person) => person.id.startsWith(CONTACT_PREFIX)
        ? Number.MAX_SAFE_INTEGER : sharedCount(person, mine, privateAllowed(person))),
    }));
    // In town now, new people, met locally, met elsewhere (lib/people-order.ts).
    const arranged = peopleDefaultGroups(groups, (person) => person, where, {
      inTown: t("people.inTownNow"),
      inTownKicker: ({ here, visiting }) => visiting ? t("people.inTownVisiting", { city: here }) : t("people.inTownVisitors", { city: here }),
      metLocal: t("people.metLocal"),
    });
    // Fresh faces: seen-enough profiles sink, 2–3 never-seen ones join the top of the new people
    // (only the new-people sections; stable for the whole visit; lib/people-discovery.ts).
    const fresh = visit && !filterCount ? freshenNewPeople(arranged, (person) => person, visit.log, visit.seed, visit.mix) : null;
    if (visit && fresh) visit.mix = fresh.mix;
    return [...(justScanned.length ? [{ key: "scanned", heading: { title: t("people.recentlyMet") }, items: justScanned }] : []), ...(fresh?.groups ?? arranged),
      ...fillerGroups(groupByCircles("people", filler, (person) => person, context.city).map(translateCircleGroup))];
  };
  const listGroups: ListGroup<Person>[] = searching
    ? shown.length + filler.length ? [{ key: REFINED && query ? "results" : "discover", heading: REFINED && query ? { kicker: t("people.resultsFor"), title: t("people.resultsQuery", { query }) } : { title: query ? t("people.matching", { query }) : t("people.toDiscover") }, items: [...shown, ...filler] }] : []
    : sort === "name"
      ? [...flatList(shown, byName), ...fillerGroups(flatList(filler, byName))]
      : nearbyGroups();
  // Count the visit once the list has something, and remember what it showed (this device only).
  const shownIds = visit && !searching && !filterCount ? shownNewPeople(listGroups, (person) => person) : [];
  const hasList = listGroups.length > 0;
  useEffect(() => {
    if (!visit || !hasList) return;
    countVisit();
    recordShown(shownIds);
  });
  const entries = [...shown, ...filler];
  // The full map (map button): real home addresses (house) and where you met (handshake), as
  // round photo pins; the legend toggles each kind (docs/specs/people-map.md).
  const located = mapPins(entries, demo.contacts, mapLayers);
  const pinKindsShown = pinKinds(entries, demo.contacts);

  const candidates = [...availablePeople, ...fillerPool, ...directoryPeople(new Set())];
  const interests = interestOptions([ownInterests(demo.me).map(({ key }) => key),
    ...candidates.map((person) => interestKeysOf(person, privateAllowed(person)))], mine);
  const languages = [...new Set(candidates.flatMap((person) => allowedProfile(person, privateAllowed(person)).languages ?? []))]
    .sort((a, b) => a.localeCompare(b));

  const filters: [CircleFilter, string][] = [
    ["all", t("people.filterNearby")],
    ["connections", t("people.filterConnections")],
    ["close", t("people.filterClose")],
    ["met", t("people.filterConnected")],
    ["following", t("people.filterFollowing")],
    ["discover", t("people.filterDiscover")],
  ];

  function open(id: string) {
    if (!guestPreview) recordEngaged(id);
    if (inAddContact) {
      const panel = id.startsWith(CONTACT_PREFIX) ? `contact:${id.slice(CONTACT_PREFIX.length)}` : `profile:${id}`;
      void goto(sectionHref("people", { preservePanel: false, query: { panel, edit: null } }));
      return;
    }
    if (id.startsWith(CONTACT_PREFIX)) {
      openPanel({ kind: "contact", id: id.slice(CONTACT_PREFIX.length) });
      return;
    }
    if (inShell) {
      openPanel({ kind: "profile", id });
      return;
    }
    state.localSelection = id;
  }

  /** Refined design: where someone lives, when that isn't around you (the heading says the rest). */
  const noteOf = (person: Person) => {
    const scanned = scannedOf(person);
    if (scanned && unsentTo(scanned)) return t("people.messageNotSent");
    const home = homeOf(person);
    return home && !nearby(home, where.here) ? home : undefined;
  };

  function cards(people: Person[]) {
    return <div className="collection-grid-container">
      <div className="sc-peoplepage collection-grid people-grid" data-compact={compact || undefined}>
        {people.map((person) => (
          <div key={person.id} data-person-id={person.id} className="sc-peoplepage">
            <ProfileCard person={person} note={noteOf(person)} firstNameOnly compact={compact} query={query} dummy={showFiller && isDemoFiller(person)} onOpen={() => open(person.id)} />
          </div>
        ))}
      </div>
    </div>;
  }

  function back() {
    state.localSelection = "";
  }

  const sampleList = <SectionList
    section="people"
    groups={state.locationFilter ? listGroups
      .map(group => ({ ...group, items: group.items.filter(person => state.locationFilter!.ids.has(person.id)) }))
      .filter(group => group.items.length > 0) : listGroups}
    empty={<p className="sc-peoplepage empty">{t(query || filterCount || state.locationFilter ? "people.noMatch" : "people.emptyNone")}</p>}
  >
    {({ items }) => cards(items)}
  </SectionList>;

  const controls = () => (
    <>
      <div
        role={"tablist"}
        aria-label={t("people.a11yFilters")}
        className={["sc-peoplepage", "tabs"].filter(Boolean).join(" ")}
      >
        {filters.map(([value, label], __index) => (
          <Fragment key={__index}>
            <button
              role={"tab"}
              aria-selected={activeFilters.relation === value}
              onClick={() => changeFilters({ ...savedFilters, relation: value })}
              className={["sc-peoplepage"].filter(Boolean).join(" ")}
            >
              {value === "close" || value === "met" ? <AudienceIcon kind={value} size={14} /> : null}{label}
            </button>
          </Fragment>
        ))}
      </div>
    </>
  );
  return (
    <LayoutMotion open={!!selected} root={()=>refs.layoutNode}>
      <div
        className={[
          "sc-peoplepage",
          "people-layout",
          !!selected ? "has-profile" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        ref={(node) => {
          refs.layoutNode = node ?? undefined;
        }}
      >
        {!guestPreview && !mapOn && !selected && tipVisible(filterCount > 0) ? <PeopleFilterTip /> : null}
        {REFINED ? <PeopleFilterSheet filters={activeFilters} profile={myProfile} languages={languages} interests={interests} mine={mine}
          count={(mapOn ? located : entries).length} onChange={changeFilters} /> :
        <FilterPanel section="people" count={(mapOn ? located : entries).length} activeCount={filterCount}
          active={filterCount > 0} onReset={() => changeFilters(emptyPeopleFilters)}>
          <div>
            <p className="filter-hint">{t("people.connections")}</p>
            {controls()}
          </div>
          {mine.size ? <InterestFilter options={interests} selected={activeFilters.interests} mine={mine}
            onChange={(selected) => changeFilters({ ...savedFilters, interests: selected })} onEdit={() => setSetup("interests")} /> :
            <fieldset className="people-filter-field">
              <legend>{t("interests.title")}</legend>
              <button type="button" className="button outline" onClick={() => setSetup("interests")}>{t("people.setupInterests")}</button>
            </fieldset>}
          <PeopleFilterFields filters={activeFilters} profile={myProfile} languages={languages}
            onChange={(next) => changeFilters(next)} onSetup={setSetup} />
          {setup ? <PeopleFilterSetup field={setup} onClose={() => setSetup(null)} /> : null}
        </FilterPanel>}
        <div ref={gridSurface} className="sc-peoplepage people-overview" data-people-density={!mapOn && !selected ? (compact ? "compact" : "regular") : undefined}>
          <SectionOverview
            section="people"
            mini={false}
            expanded={mapOn}
            onCollapse={() => setMapView("people", false)}
            locationFilter={state.locationFilter && { name: state.locationFilter.name, clear: () => { state.locationFilter = undefined; } }}
            listLabel={view === "travel" ? t("people.listTravel") : t("people.list")}
            listClassName="sc-peoplepage page-content people-list section-card-width"
            map={
              <div className="map osm" data-component="SectionMap">
                <MapBoundary>
                  <PeopleMap pins={located} center={knownCity(context.city)} onOpen={open} onOpenCluster={pins => {
                    state.locationFilter = mapLocationFilter(pins.map(pin => pin.personId ?? pin.id), pins.map(pin => pin.place));
                    setMapView("people", false);
                  }}>
                    <PeopleMapLegend kinds={pinKindsShown} layers={mapLayers} onChange={setMapLayers} />
                  </PeopleMap>
                </MapBoundary>
              </div>
            }
          >
            <h1 className="sc-peoplepage sr-only">{t("people.title")}</h1>
            {/* Check-ins: at the very top, above the location line and distance sorting (check-ins.md). */}
            {!state.locationFilter && !guestPreview && !searching ? <PeopleCheckins onOpen={open} /> : null}
            {/* Where you are shown: the very top, above requests and section captions (people-location.md). */}
            {!state.locationFilter && !guestPreview && !searching ? <PeopleLocation /> : null}
            {/* One request stack (docs/specs/message-requests.md, docs/specs/invite-links.md): "Wants
                to message you" (never for guests) and "Says you've met", one card at a time. */}
            {!state.locationFilter && !(REFINED && query) && <PeopleRequests
              messages={guestPreview ? [] : undefined}
              meet={!REAL_BACKEND || connections ? incomingRequests : null}
              onAcceptMeet={acceptRequest}
              onRejectMeet={rejectRequest}
            />}
            {sampleList}
            {!state.locationFilter && directoryMode && (!directoryDone || directory.failed) ? (
              <DirectoryMore
                loading={directory.loading}
                failed={directory.failed}
                empty={!directory.entries.length}
                onMore={() => void loadDirectory(fetchDirectory, directoryMode, near, directory.entries.length > 0 && !directory.failed)}
              />
            ) : null}
          </SectionOverview>
        </div>
        {selected &&
        ([...availablePeople, ...fillerPool].some((person) => person.id === selected) ||
          isPopulationPersonId(selected)) ? (
          <>
            <div
              ref={paneMotion}
              className={["sc-peoplepage", "profile-pane"]
                .filter(Boolean)
                .join(" ")}
            >
              <Fragment key={selected}>
                <ProfilePage
                  personId={selected}
                  panel
                  onBack={back}
                ></ProfilePage>
              </Fragment>
            </div>
          </>
        ) : null}
      </div>
    </LayoutMotion>
  );
}
