import FilterPanel from "#lib/components/FilterPanel";
import MapBoundary from "#lib/components/MapBoundary";
import LayoutMotion from '#lib/LayoutMotion';
import {
  Fragment,
  Suspense,
  lazy,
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
import { usePage } from "#lib/router";
import { demoSettings } from "#lib/demo-settings";
import { isPopulationPersonId } from "#lib/population";
import { populationPeople } from "#lib/population-state";
import { demo, ui } from "#lib/demo";
import {
  circleContext,
  peopleCircles,
  orderPeople,
  relationMatches,
  type CircleFilter,
  type PeopleCircle,
} from "#lib/circles";
import ProfileCard from "#lib/components/ProfileCard";
import { contactPerson, CONTACT_PREFIX, placeContacts } from "#lib/contact-cards";
import { contactCities } from "#lib/contact-cards";
import ProfilePage from "./ProfilePage";
import { mapPins, visitorGroups } from "#lib/people-map";
import { areaAt, knownCity } from "#lib/places";
import { COUNTRY_CODES, LEVELS, areaFor, seedArea, type AreaLevel, type MapView } from "#lib/map-area";
import SectionList from "#lib/components/SectionList";
import SectionOverview from "#lib/components/SectionOverview";
import { flatList, groupByPlace, type ListGroup } from "#lib/list-groups";
import { fadeDuration } from "#lib/motion";
import { floating, setMapView, sortOf } from "#lib/floating";

// Leaflet loads only when the map view is first shown.
const PeopleMap = lazy(() => import("#lib/components/PeopleMap"));
type PeopleView = "grid" | "map";
interface Props {
  view?: "nearby" | "travel";
  inShell?: boolean;
}

export default function PeoplePage({
  view = "nearby",
  inShell = false,
}: Props) {
  useStore();
  const page = usePage();
  const paneMotion = usePaneMotion();
  const state = useMutableState(() => ({
    localSelection: null as string | null,
    filter: "all" as CircleFilter,
    interests: [] as string[],
  }));
  // The map button lives in the app shell (always mounted); the choice is shared state.
  const peopleView: PeopleView = floating.maps.people ? "map" : "grid";
  function chooseView(next: PeopleView) {
    if (next !== peopleView) setMapView("people", next === "map");
  }
  // Grid ↔ map: the mini map at the top grows to full screen and back (SectionOverview).
  // "Friends around …" follows the map: debounced, cached lookups; the last name stays
  // while loading and on errors, and a new name crossfades in.
  const [areaName, setAreaName] = useState<string | null>(null);
  const areaTimer = useRef(0);
  const areaRequest = useRef(0);
  const areaNode = useRef<HTMLSpanElement>(null);
  // Only the answer for the latest view is shown: an older (slower) answer that arrives
  // after a newer view is ignored, so a fast zoom never leaves a stale title. Older
  // lookups still finish and fill the cache, which the newer view reuses.
  // The last view's zoom and the level of the title shown for it.
  const areaView = useRef<{ zoom: number; level: AreaLevel }>({ zoom: Infinity, level: "city" });
  function viewChanged(view: MapView) {
    // Your own city's names are known without a lookup (see seedArea).
    const home = knownCity(context.city);
    if (home) seedArea(home, { city: context.city, country: context.country, countryCode: COUNTRY_CODES[context.country] });
    clearTimeout(areaTimer.current);
    const request = ++areaRequest.current;
    const lookup = (latitude: number, longitude: number) => areaAt(latitude, longitude, AbortSignal.timeout(8000));
    // First, from what is already known (no network, instant): the level from the zoom and
    // the visible area, the name from the cache. Then the full answer refines it.
    // Zooming out, it never shows a lower level than the title already shown.
    const zoomingOut = view.zoom < areaView.current.zoom;
    areaView.current.zoom = view.zoom;
    areaFor(view, lookup, { cacheOnly: true })
      .then(({ name, level }) => {
        if (request !== areaRequest.current) return;
        if (zoomingOut && LEVELS.indexOf(level) < LEVELS.indexOf(areaView.current.level)) return;
        areaView.current.level = level;
        setAreaName(name);
      })
      .catch(() => {});
    // One retry when Photon refuses a burst (rate limit); otherwise the last name stays.
    const run = (retry: boolean) =>
      areaFor(view, lookup)
        .then(({ name, level }) => {
          if (request !== areaRequest.current) return;
          areaView.current.level = level;
          setAreaName(name);
        })
        .catch(() => {
          if (retry && request === areaRequest.current) areaTimer.current = window.setTimeout(() => run(false), 1200);
        });
    areaTimer.current = window.setTimeout(() => run(true), 400);
  }
  useEffect(() => () => clearTimeout(areaTimer.current), []);
  const shownArea = useRef<string | null>(null);
  useLayoutEffect(() => {
    if (shownArea.current !== null && shownArea.current !== areaName)
      areaNode.current?.animate({ opacity: [0, 1] }, { duration: fadeDuration, easing: "ease-in-out" });
    shownArea.current = areaName;
  }, [areaName]);
  const refs = useRef({
    layoutNode: undefined as HTMLElement | undefined,
    previousOpen: undefined as boolean | undefined,
  }).current;
  let selected = inShell
    ? ""
    : (state.localSelection ?? page.url.searchParams.get("person") ?? "");


  let availablePeople = populationPeople(
    demo.people,
    demoSettings.nearbyPeople,
  );

  let matches = availablePeople.filter(
    (person) =>
      relationMatches(person, state.filter) &&
      (!state.interests.length || state.interests.some((interest) => person.interests.includes(interest))) &&
      `${person.name} ${person.tagline} ${person.homeCity ?? person.location} ${person.connected ? (person.currentCity ?? "") : ""} ${person.country ?? ""} ${person.interests.join(" ")}`
        .toLocaleLowerCase("en")
        .includes(ui.search.trim().toLocaleLowerCase("en")),
  );

  // Saved contacts count as people you have met; they have no follow, close-friend or interest data.
  const contactsShown =
    (state.filter === "all" || state.filter === "met") && !state.interests.length;
  const query = ui.search.trim().toLocaleLowerCase("en");
  const contactMatches = contactsShown && query
    ? demo.contacts.filter((contact) => {
        const { home, met } = contactCities(contact);
        return `${contactPerson(contact).name} ${home.join(" ")} ${met ?? ""} ${contact.meetingPlace?.name ?? ""}`
          .toLocaleLowerCase("en")
          .includes(query);
      })
    : [];

  let groups = (() => {
    if (state.filter === "discover" || ui.search.trim()) {
      const found = [...contactMatches.map(contactPerson), ...orderPeople(matches)];
      return found.length
        ? [
            {
              id: "discover",
              tier: 8,
              title: ui.search.trim()
                ? `People matching “${ui.search.trim()}”`
                : "People to discover",
              people: found,
            } satisfies PeopleCircle,
          ]
        : [];
    }
    const context = circleContext(demo.me);
    const circles = peopleCircles(matches, context);
    return contactsShown ? placeContacts(circles, demo.contacts, context) : circles;
  })();

  const context = circleContext(demo.me);
  // The list: nearby first (grouped by city, nearest first), A–Z (flat), or search results.
  const sort = sortOf("people");
  const entries = groups.flatMap((group) => group.people.map((person) => ({ person, group })));
  const listGroups: ListGroup<(typeof entries)[number]>[] =
    groups[0]?.id === "discover"
      ? [{ key: "discover", heading: { title: groups[0].title }, items: entries }]
      : sort === "name"
        ? flatList(entries, (a, b) => a.person.name.localeCompare(b.person.name))
        : groupByPlace("people", entries, ({ group }) => (group.city ? { city: group.city } : null), context.city, ({ group }) => group.title);
  // The map always shows (mini on top, or expanded): pins and visiting friends.
  const located = mapPins(groups.flatMap((group) => group.people), demo.contacts);
  const visitors = visitorGroups(demo.people);

  const interests = [...new Set(availablePeople.flatMap((person) => person.interests))].sort((a, b) => a.localeCompare(b));

  const filters: [CircleFilter, string][] = [
    ["all", "Nearby"],
    ["close", "Close friends"],
    ["met", "Connected people"],
    ["following", "Following"],
    ["discover", "Discover"],
  ];

  function open(id: string) {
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

  function back() {
    state.localSelection = "";
  }

  const viewTabs = () => (
    <div role="tablist" aria-label="People view" className={["sc-peoplepage", "tabs"].join(" ")}>
      {(["grid", "map"] as const).map((value) => (
        <button key={value} role="tab" aria-selected={peopleView === value} onClick={() => chooseView(value)} className="sc-peoplepage">
          {value === "grid" ? "Grid" : "Map"}
        </button>
      ))}
    </div>
  );

  const controls = () => (
    <>
      <div
        role={"tablist"}
        aria-label={"People filters"}
        className={["sc-peoplepage", "tabs"].filter(Boolean).join(" ")}
      >
        {filters.map(([value, label], __index) => (
          <Fragment key={__index}>
            <button
              role={"tab"}
              aria-selected={state.filter === value}
              onClick={() => (state.filter = value)}
              className={["sc-peoplepage"].filter(Boolean).join(" ")}
            >
              {label}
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
        <FilterPanel section="people" active={state.filter !== "all" || state.interests.length > 0} onReset={() => { state.filter = "all"; state.interests = []; }}>
          <div>
            <p className="filter-hint">View</p>
            {viewTabs()}
          </div>
          <div>
            <p className="filter-hint">Connections</p>
            {controls()}
          </div>
          <fieldset>
            <legend>Interests</legend>
            <div className="interest-options">
              {interests.map((interest) => (
                <label key={interest}>
                  <input type="checkbox" checked={state.interests.includes(interest)} onChange={() => {
                    state.interests = state.interests.includes(interest)
                      ? state.interests.filter((value) => value !== interest)
                      : [...state.interests, interest];
                  }} />
                  <span>{interest}</span>
                </label>
              ))}
            </div>
            <p className="filter-hint">Match any selected interest.</p>
          </fieldset>
        </FilterPanel>
        <div className="sc-peoplepage people-overview">
          <SectionOverview
            section="people"
            expanded={peopleView === "map"}
            onCollapse={() => setMapView("people", false)}
            listLabel={view === "travel" ? "People for your upcoming visit" : "People by city"}
            listClassName="sc-peoplepage page-content people-list"
            mapTitle={
              <>
                <h1 id="people-map-title" className="sc-peoplepage">
                  {ui.search.trim() ? (
                    `Friends matching “${ui.search.trim()}”`
                  ) : (
                    <>
                      Friends around{" "}
                      <span ref={areaNode} className="sc-peoplepage area-name">
                        {areaName ?? context.city}
                      </span>
                    </>
                  )}
                </h1>
                <p className="sc-peoplepage distance">Only friends who shared their address with you, and addresses you saved</p>
              </>
            }
            map={
              <div className="map osm" data-component="SectionMap">
                <MapBoundary>
                  <Suspense fallback={null}>
                    <PeopleMap
                      pins={located}
                      visitors={visitors}
                      center={knownCity(context.city)}
                      gestures={peopleView === "map" ? "full" : "cooperative"}
                      onTap={() => setMapView("people", true)}
                      onOpen={open}
                      onViewChange={viewChanged}
                    />
                  </Suspense>
                </MapBoundary>
              </div>
            }
          >
            <h1 className="sc-peoplepage sr-only">People</h1>
            <SectionList
              section="people"
              groups={listGroups}
              empty={<p className={["sc-peoplepage", "empty"].filter(Boolean).join(" ")}>{"No people match. Try another name or explore Discover."}</p>}
            >
              {(group) => (
                <div className={["sc-peoplepage", "people-grid"].filter(Boolean).join(" ")}>
                  {group.items.map(({ person }) => (
                    <div key={person.id} data-person-id={person.id} className="sc-peoplepage">
                      <ProfileCard person={person} onOpen={() => open(person.id)}></ProfileCard>
                    </div>
                  ))}
                </div>
              )}
            </SectionList>
          </SectionOverview>
        </div>
        {selected &&
        (availablePeople.some((person) => person.id === selected) ||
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
