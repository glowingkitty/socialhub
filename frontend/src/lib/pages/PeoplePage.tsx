import FilterPanel from "#lib/components/FilterPanel";
import LayoutMotion from '#lib/LayoutMotion';
import {
  Fragment,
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
import ProfilePage from "./ProfilePage";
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

  let groups = (() => {
    if (state.filter === "discover" || ui.search.trim())
      return matches.length
        ? [
            {
              id: "discover",
              tier: 8,
              title: ui.search.trim()
                ? `People matching “${ui.search.trim()}”`
                : "People to discover",
              people: orderPeople(matches),
            } satisfies PeopleCircle,
          ]
        : [];
    return peopleCircles(matches, circleContext(demo.me));
  })();

  const interests = [...new Set(availablePeople.flatMap((person) => person.interests))].sort((a, b) => a.localeCompare(b));

  const filters: [CircleFilter, string][] = [
    ["all", "Nearby"],
    ["close", "Close friends"],
    ["met", "Connected people"],
    ["following", "Following"],
    ["discover", "Discover"],
  ];

  function open(id: string) {
    if (inShell) {
      openPanel({ kind: "profile", id });
      return;
    }
    state.localSelection = id;
  }

  function back() {
    state.localSelection = "";
  }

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
        <section
          aria-label={
            view === "travel"
              ? "People for your upcoming visit"
              : "People by city"
          }
          className={["sc-peoplepage", "page-content people-list"]
            .filter(Boolean)
            .join(" ")}
        >
          {!groups.length ? (
            <>
              <header
                className={["sc-peoplepage", "people-heading"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <h1 className={["sc-peoplepage"].filter(Boolean).join(" ")}>
                  {"People nearby"}
                </h1>
              </header>
              <p
                className={["sc-peoplepage", "empty"].filter(Boolean).join(" ")}
              >
                {"No people match. Try another name or explore Discover."}
              </p>
            </>
          ) : null}
          {groups.map((group, index) => (
            <Fragment key={group.id}>
              <section
                data-circle={group.id}
                data-tier={group.tier}
                aria-labelledby={`people-circle-${index}`}
                className={["sc-peoplepage", "people-circle"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <header
                  className={[
                    "sc-peoplepage",
                    "people-heading",
                    index > 0 ? "later" : "",
                  ]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {index === 0 ? (
                    <>
                      <h1
                        id={`people-circle-${index}`}
                        className={["sc-peoplepage"].filter(Boolean).join(" ")}
                      >
                        {group.title}
                      </h1>
                      {group.distanceKm !== undefined ? (
                        <>
                          <p
                            className={["sc-peoplepage", "distance"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {group.distanceKm === 0
                              ? "Your city"
                              : `About ${group.distanceKm} km away`}
                          </p>
                        </>
                      ) : null}
                    </>
                  ) : (
                    <>
                      <h2
                        id={`people-circle-${index}`}
                        className={["sc-peoplepage"].filter(Boolean).join(" ")}
                      >
                        {group.title}
                      </h2>
                      {group.distanceKm !== undefined ? (
                        <>
                          <p
                            className={["sc-peoplepage", "distance"]
                              .filter(Boolean)
                              .join(" ")}
                          >
                            {group.distanceKm === 0
                              ? "Your city"
                              : `About ${group.distanceKm} km away`}
                          </p>
                        </>
                      ) : null}
                    </>
                  )}
                </header>
                <div
                  className={["sc-peoplepage", "people-grid"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {group.people.map((person, __index) => (
                    <Fragment key={person.id}>
                      <div
                        data-person-id={person.id}
                        className={["sc-peoplepage"].filter(Boolean).join(" ")}
                      >
                        <ProfileCard
                          person={person}
                          onOpen={() => open(person.id)}
                        ></ProfileCard>
                      </div>
                    </Fragment>
                  ))}
                </div>
              </section>
            </Fragment>
          ))}
        </section>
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
