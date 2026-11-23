import { notify } from "#lib/demo";
import FilterPanel from "#lib/components/FilterPanel";
import { backend, REAL_BACKEND } from "#lib/backend";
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
import { mapPins } from "#lib/people-map";
import { knownCity } from "#lib/places";
import SectionList from "#lib/components/SectionList";
import SectionOverview from "#lib/components/SectionOverview";
import { flatList, groupByPlace, type ListGroup } from "#lib/list-groups";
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
  // Grid ↔ full map: the shell's map button (SectionOverview, no mini map for People).
  const refs = useRef({
    layoutNode: undefined as HTMLElement | undefined,
    previousOpen: undefined as boolean | undefined,
  }).current;
  let selected = inShell
    ? ""
    : (state.localSelection ?? page.url.searchParams.get("person") ?? "");


  useEffect(() => {
    void backend().refreshPeople?.().catch((error: Error) => notify(error.message));
  }, []);

  // The real build lists synchronized contacts and accepted account connections.
  let availablePeople = REAL_BACKEND
    ? demo.people.filter((person) => person.id.startsWith("acct:") && (person.connected || person.following))
    : populationPeople(demo.people, demoSettings.nearbyPeople);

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
    (state.filter === "all" || state.filter === "met" || (REAL_BACKEND && state.filter === "close")) && !state.interests.length;
  const savedContacts = REAL_BACKEND && state.filter === "close"
    ? demo.contacts.filter((contact) => contact.closeFriend)
    : demo.contacts;
  const query = ui.search.trim().toLocaleLowerCase("en");
  const contactMatches = contactsShown && query
    ? savedContacts.filter((contact) => {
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
    return contactsShown ? placeContacts(circles, savedContacts, context) : circles;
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
        : groupByPlace("people", entries, ({ group }) => (group.city ? { city: group.city } : null), context.city, ({ group }) => group.title, ({ person }) =>
            person.closeFriend ? "close" : "met",
          );
  // The full map (map button): only real home addresses, as round photo pins.
  const located = mapPins(groups.flatMap((group) => group.people), demo.contacts);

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
            mini={false}
            expanded={peopleView === "map"}
            onCollapse={() => setMapView("people", false)}
            listLabel={view === "travel" ? "People for your upcoming visit" : "People by city"}
            listClassName="sc-peoplepage page-content people-list"
            map={
              <div className="map osm" data-component="SectionMap">
                <MapBoundary>
                  <Suspense fallback={null}>
                    <PeopleMap pins={located} center={knownCity(context.city)} onOpen={open} />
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
