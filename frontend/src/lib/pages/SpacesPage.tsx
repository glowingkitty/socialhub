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
import SpaceEditSheet from "#lib/components/SpaceEditSheet";
import SpaceCommunities from "#lib/components/SpaceCommunities";
import CommunityListingSource from "#lib/components/CommunityListingSource";
import { t, useLanguage } from "#lib/i18n";
import { interestOptions, matchesInterests, ownMatchKeys } from "#lib/interests";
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
  useMutableState,
  useMount,
  useUnmount,
  tick,
  untrack,
} from "./page-state";
import "./SpacesPage.css";
import Icon from "#lib/components/Icon";
import { sectionHref } from "#lib/navigation";
import GatheringUnavailable from "#lib/components/GatheringUnavailable";
import { panels, openPanel, closePanel } from "#lib/panels";
import { demo, ui, toggleSpace, personById, saveDemo } from "#lib/demo";
import GatheringCard from "#lib/components/GatheringCard";
import CommunityMap from "#lib/components/CommunityMap";
import { floating, setMapView, sortOf } from "#lib/floating";
import SectionOverview from "#lib/components/SectionOverview";
import SectionList from "#lib/components/SectionList";
import { flatList, groupByPlace, type ListGroup } from "#lib/list-groups";
import { gatheringPoint } from "#lib/gathering-geo";
import { circleContext } from "#lib/circles";
import type { SpaceItem } from "#lib/types";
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
    selectionOverride: null as string | null,
    filter: "all",
    interests: [] as string[],
    websiteInfo: false,
    editing: false,
    detailTab: "about" as "about" | "events" | "communities",
  }));
  const refs = useRef({
    locationElement: undefined as HTMLDivElement | undefined,
  }).current;
  // The shell's map button expands the overview map to full screen (list mode only).
  const mapExpanded = allItems.length > 0 && !!floating.maps.spaces && !panel;
  let selected = allItems.find(
    (item) =>
      item.id ===
      (state.selectionOverride ??
        initialSelectedId ??
        (inShell ? "" : demo.selectedSpace)),
  );

  const fillerSelected = !!selected?.dummy;
  const query = ui.search;
  const mine = ownMatchKeys(demo.me);
  const matchingHosts = selected && query.trim()
    ? [...new Set([selected.host, selected.hostId ? personById(selected.hostId).name : undefined])]
        .filter((host): host is string => !!host && matchesSearch(query, host))
    : [];
  let items = allItems.filter(
    (item) =>
      (state.filter === "all" || !item.dummy && item.saved) &&
      matchesInterests(item.interests, state.interests) &&
      matchesGathering(query, item, item.hostId ? personById(item.hostId).name : undefined),
  );

  // The list: nearby first (by city) or A–Z (flat).
  const here = circleContext(sample ? sampleMe : demo.me).city;
  const group = (list: SpaceItem[], filler: boolean): ListGroup<SpaceItem>[] =>
    sortOf("spaces") === "name"
      ? flatList(list, (a, b) => a.title.localeCompare(b.title))
      : groupByPlace("spaces", list, (item) => (REAL_BACKEND && !filler ? { city: item.city } : { point: gatheringPoint(item) }), here);
  // The filler always after every real group.
  const groups = [...group(items.filter((item) => !item.dummy), false), ...fillerGroups(group(items.filter((item) => item.dummy), true))];
  // The space open in the side panel stays highlighted on the overview map.
  const openId = panels.selected?.kind === "space" ? panels.selected.id : "";

  function select(id: string) {
    state.detailTab = "about";
    state.editing = false;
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

  return (
    <>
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
              <div
                className={["sc-spacespage", "compact-location"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <CommunityMap
                  kind={"space"}
                  items={[selected]}
                  selectedId={selected.id}
                  onSelect={select}
                ></CommunityMap>
              </div>
              <button
                onClick={() => select("")}
                aria-label={t("events.backTo", { label: backLabel })}
                className={["sc-spacespage", "back"].filter(Boolean).join(" ")}
              >
                <Icon name={"memberBack"} width={14} height={24}></Icon>
                {backLabel}
              </button>
              <div
                className={["sc-spacespage", "detail-grid"]
                  .filter(Boolean)
                  .join(" ")}
              >
                <div
                  className={["sc-spacespage", "overview", selected.image ? "" : "no-hero"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  {selected.image ? (
                    <img
                      src={pictureSrc(`space/${selected.id}`, selected.image)}
                      alt={selected.title}
                      className={["sc-spacespage", "hero"]
                        .filter(Boolean)
                        .join(" ")}
                    />
                  ) : null}
                  <h1 className={["sc-spacespage"].filter(Boolean).join(" ")}>
                    <Highlight text={selected.title} query={query} />
                  </h1>
                  {fillerSelected ? <DummyLabel /> : null}
                  <p
                    className={["sc-spacespage", "rating"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {selected.rating}
                  </p>
                  <div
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
                      {selected.visitors.length ? (
                        <>{selected.visitors.length > 1 ? t("spaces.visitorsMore", { name: personById(selected.visitors[0]).name.split(" ")[0], count: selected.visitors.length - 1 }) : t("spaces.visitorsOne", { name: personById(selected.visitors[0]).name.split(" ")[0] })}</>
                      ) : (
                        <>{t("spaces.nextPlace")}</>
                      )}
                    </span>
                  </div>
                  <div
                    className={["sc-spacespage", "space-actions"]
                      .filter(Boolean)
                      .join(" ")}
                  >
                    {!selected.listingSource ? <button
                      aria-expanded={state.websiteInfo}
                      onClick={() => (state.websiteInfo = !state.websiteInfo)}
                      className={["sc-spacespage", "round-action"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("spaces.website")}
                    </button> : null}
                    <button
                      onClick={async () => {
                        state.detailTab = "about";
                        await tick();
                        refs.locationElement?.scrollIntoView({ block: "center", behavior: "smooth" });
                      }}
                      className={["sc-spacespage", "round-action"]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {t("spaces.navigate")}
                    </button>
                    <button
                      aria-pressed={selected.saved}
                      disabled={sample || fillerSelected}
                      onClick={() => {
                        const spaces = backend().spaces;
                        if (spaces) void spaces.save(selected!.id, !selected!.saved).catch((error: Error) => notify(error.message));
                        else toggleSpace(selected!.id);
                      }}
                      className={[
                        "sc-spacespage",
                        "save",
                        selected.saved ? "saved" : "",
                      ]
                        .filter(Boolean)
                        .join(" ")}
                    >
                      {selected.saved ? t("spaces.saved") : t("spaces.save")}
                    </button>
                  </div>
                  {fillerSelected ? <DummyHint>{FILLER_HINT.space}</DummyHint> : null}
                  {selected.owned && backend().spaces?.update && <button className="button outline" type="button" onClick={() => (state.editing = true)}>
                    {t("spaces.editSpace")}
                  </button>}
                  {state.editing && selected.owned && <SpaceEditSheet key={selected.id} space={selected} onClose={() => (state.editing = false)} />}
                  {!selected.dummy && <GatheringShare kind="space" id={selected.id} />}
                  {state.websiteInfo && !selected.listingSource ? (
                    <>
                      <p
                        role={"status"}
                        className={["sc-spacespage", "website-note"]
                          .filter(Boolean)
                          .join(" ")}
                      >
                        {REAL_BACKEND ? t("spaces.noWebsite") : t("spaces.noWebsiteSample")}
                      </p>
                    </>
                  ) : null}
                </div>
                <div className="sc-spacespage space-detail-tabs" role="group" aria-label={t("common.spaces")}>
                  {([
                    ["about", t("profile.tabAbout")],
                    ["events", t("common.events")],
                    ["communities", t("groups.communityTab")],
                  ] as const).map(([id, label]) => <button key={id} type="button" className="button outline"
                    aria-pressed={state.detailTab === id} onClick={() => (state.detailTab = id)}>{label}</button>)}
                </div>
                {state.detailTab === "communities" && <SpaceCommunities key={selected.id} space={selected} spaces={allItems}
                  onCreated={({ channelId }) => openPanel({ kind: "chat", id: channelId })} />}
                {state.detailTab === "events" && <div className="sc-spacespage space-linked-events">
                  {demo.events.filter(event => event.spaceId === selected!.id).map(event =>
                    <button className="button outline" type="button" key={event.id} onClick={() => openPanel({ kind: "event", id: event.id })}>{event.title}</button>)}
                  {!demo.events.some(event => event.spaceId === selected!.id) && <p>{t("spaces.noLinkedEvents")}</p>}
                </div>}
                {state.detailTab === "about" &&
                <div
                  className={["sc-spacespage", "information"]
                    .filter(Boolean)
                    .join(" ")}
                >
                  <p className={["sc-spacespage"].filter(Boolean).join(" ")}>
                    <Highlight text={selected.description} query={query} />
                  </p>
                  <InterestChips items={(selected.interests ?? []).map((key) => ({ key, private: false }))} mine={mine} />
                  {selected.listingSource ? <CommunityListingSource kind="space" source={selected.listingSource} website={selected.website} /> : null}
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
                    {communityPlaces(selected).map((place) => {
                      const sharing = allItems.filter((community) => community.id !== selected!.id
                        && communityPlaces(community).some((other) => other.id === place.id));
                      return <div key={place.id}>
                        <p><Highlight text={place.address} query={query} /></p>
                        {sharing.length > 0 && <div>
                          <p>{t("spaces.alsoMeetsHere")}</p>
                          {sharing.map((community) => <button key={community.id} type="button" className="button outline"
                            onClick={() => select(community.id)}>{community.title}</button>)}
                        </div>}
                      </div>;
                    })}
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
                    ref={(node) => {
                      refs.locationElement = node ?? undefined;
                    }}
                  >
                    <CommunityMap
                      kind={"space"}
                      items={[selected]}
                      selectedId={selected.id}
                      onSelect={select}
                    ></CommunityMap>
                  </div>
                  <h3 className={["sc-spacespage"].filter(Boolean).join(" ")}>
                    {t("spaces.familiarFaces")}
                  </h3>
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
                </div>}
              </div>
            </article>
          </>
        ) : (
          <>
            <SectionOverview
              section="spaces"
              expanded={mapExpanded}
              onCollapse={() => setMapView("spaces", false)}
              listLabel={t("spaces.communitySpaces")}
              listClassName="sc-spacespage list section-card-width"
              map={(
                <CommunityMap
                  kind={"space"}
                  items={items}
                  selectedId={openId}
                  onSelect={select}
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
              <FilterPanel section="spaces" count={items.length} active={state.filter !== "all" || state.interests.length > 0} activeCount={Number(state.filter !== "all") + state.interests.length} onReset={() => { state.filter = "all"; state.interests = []; }}>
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
                </FilterPanel>
              <SectionList
                section="spaces"
                groups={groups}
                empty={
                  <p className={["sc-spacespage", "empty"].filter(Boolean).join(" ")}>
                    {gatheringEmptyText("space", { search: query, filter: state.filter, interests: state.interests })}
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
