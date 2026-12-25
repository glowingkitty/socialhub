import { watchScrollActivity, watchScrollDirection } from "#lib/scroll-activity";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import { floating } from "#lib/floating";
import { useContext, useEffect, useLayoutEffect, useRef, useState, type CSSProperties } from "react";
import { ViewChromeContext } from "#lib/view-chrome";
import Icon from "./Icon";
import "./ViewControls.css";
import { t } from "#lib/i18n";

interface Props {
  filterId: string;
  filterVisible?: boolean;
  mapVisible?: boolean;
  mapOn: boolean;
  gridOn?: boolean;
  inert?: boolean;
  search?: string;
  onMap?: () => void;
  onGrid?: () => void;
  /** Refined design: search has its own button in front. */
  onSearch?: () => void;
  initiallyCollapsed?: boolean;
  restoreOnly?: boolean;
  sectionCollapse?: { collapsed: boolean; collapse: () => void; restore: () => void };
}

export default function ViewControls({
  filterId, onMap, filterVisible = true, mapVisible = !!onMap, mapOn, gridOn, inert, search, onGrid, onSearch, initiallyCollapsed = false, restoreOnly = false,
  sectionCollapse,
}: Props) {
  const filter = floating.filters[filterId];
  const chrome = useContext(ViewChromeContext);
  const blocked = chrome?.blocked ?? false;
  const hideChrome = chrome?.hide;
  // The refined magnifier shows a kept search itself; the funnel then stands for the filters alone.
  const active = filter?.active || (!(REFINED && onSearch) && !!search?.trim());
  const searched = search?.trim() ? [t("people.resultsFor"), t("people.resultsQuery", { query: search.trim() })].join(" ") : undefined;
  const [collapsedFor, setCollapsedFor] = useState(initiallyCollapsed ? filterId : "");
  const handle = useRef<HTMLButtonElement>(null);
  const filterButton = useRef<HTMLButtonElement>(null);
  const previousScope = useRef(filterId);
  const canCollapse = mapVisible || (filterVisible && !!sectionCollapse) || (restoreOnly && chrome?.canHide);
  const collapsed = canCollapse && !blocked && (restoreOnly ? chrome?.hidden : sectionCollapse?.collapsed ?? (collapsedFor === filterId));
  const collapseSection = sectionCollapse?.collapse;
  const restoreSection = sectionCollapse?.restore;
  // An opened map moves the page to itself; its own button has to stay to close it again.
  const tracking = canCollapse && !restoreOnly && !inert && !filter?.open && !blocked && !(REFINED && mapOn);

  // Opened from a post further down, the buttons may already be away: the one that closes the map comes back.
  useEffect(() => { if (REFINED && mapOn) setCollapsedFor(""); }, [mapOn]);
  useEffect(() => {
    if (previousScope.current === filterId) return;
    previousScope.current = filterId;
    setCollapsedFor("");
  }, [filterId]);

  useEffect(() => { if (blocked) setCollapsedFor(""); }, [blocked]);
  useLayoutEffect(() => {
    if (!tracking) return;
    const pane = handle.current?.closest<HTMLElement>(".context-pane");
    return (REFINED ? watchScrollDirection : watchScrollActivity)(pane ?? window, () => {
      if (collapseSection) collapseSection();
      else {
        setCollapsedFor(filterId);
        // On an opened page the shell itself hides the bars, and only while the page moves (AppShell):
        // hidden from here, the back button would stay away until the page is scrolled back.
        if (!REFINED || !pane) hideChrome?.();
      }
    }, restoreSection ?? (() => setCollapsedFor("")));
  }, [collapseSection, restoreSection, filterId, hideChrome, tracking]);

  const controls = <>
      {!restoreOnly && <>
      {REFINED && onSearch ? (
        <button type="button" className="sc-appshell view-fab search-fab" aria-label={t("shell.searchThisSection")} data-active={!!searched || undefined}
          aria-description={searched}
          data-stack-hidden={collapsed || undefined} inert={inert || collapsed} onClick={onSearch}>
          <Lucide name="search" size={21} />
        </button>
      ) : null}
      {onGrid ? (
        <button
          type="button"
          className="sc-appshell grid-fab"
          aria-label={gridOn ? t("a11y.showList") : t("a11y.showGrid")}
          data-grid-on={gridOn || undefined}
          data-stack-hidden={collapsed || undefined}
          inert={inert || collapsed}
          onClick={onGrid}
        >
          {REFINED ? <Lucide name={gridOn ? "text" : "layout-grid"} size={21} /> : <><GridIcon />
          <ListIcon /></>}
        </button>
      ) : null}
      <button
        type="button"
        aria-label={mapOn ? t("a11y.hideMap") : t("a11y.showMap")}
        aria-pressed={mapOn}
        data-map-on={mapOn || undefined}
        data-stack-hidden={collapsed || undefined}
        aria-hidden={!mapVisible || undefined}
        inert={!mapVisible || inert || collapsed}
        onClick={onMap}
        className={`sc-appshell view-fab map-fab${mapVisible ? "" : " fab-hidden"}`}
      >
        {REFINED ? <Lucide name="map" size={21} /> : <svg className="sc-appshell view-fab-icon map-icon" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinejoin="round">
          <path d="M2.5 5.5 8.5 3l7 2.5 6-2.5v15.5l-6 2.5-7-2.5-6 2.5z" />
          <path d="M8.5 3v15.5M15.5 5.5V21" />
        </svg>}
      </button>
      <button
        ref={filterButton}
        type="button"
        className={`sc-appshell filter-fab${filterVisible ? "" : " fab-hidden"}`}
        aria-label={t("a11y.searchAndFilter")}
        aria-haspopup="dialog"
        aria-expanded={!!filter?.open}
        aria-controls={filterVisible ? filterId : undefined}
        popoverTarget={filterVisible ? filterId : undefined}
        aria-hidden={!filterVisible || undefined}
        data-stack-hidden={collapsed || undefined}
        inert={!filterVisible || inert || collapsed}
        data-active={active || undefined}
        aria-description={filter?.count ? t("a11y.activeFilters", { count: filter.count }) : undefined}
      >
        {REFINED ? <Lucide name="funnel" size={21} /> : <Icon name="filter" />}
        {active ? (filter?.count
          ? <span className="filter-indicator filter-count" aria-hidden="true">{filter.count}</span>
          : <span className="filter-indicator" />) : null}
      </button>
      </>}
      <button
        ref={handle}
        type="button"
        className={`sc-appshell options-fab${restoreOnly ? " detail-options-fab" : ""}`}
        aria-label={t("a11y.showControls")}
        aria-expanded={false}
        data-stack-hidden={!collapsed || undefined}
        inert={inert || !collapsed}
        onClick={(event) => {
          setCollapsedFor("");
          chrome?.restore();
          if (event.detail === 0) {
            const next = filterButton.current ??
              handle.current?.closest(".context-pane, .profile-page")?.querySelector<HTMLButtonElement>(".back, .project-breadcrumb");
            requestAnimationFrame(() => next?.focus({ preventScroll: true }));
          }
        }}
      >
        {REFINED ? <Lucide name="sliders-horizontal" size={20} /> : <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <path d="m6 15 6-6 6 6" strokeLinejoin="round" />
        </svg>}
      </button>
    </>;
  if (!REFINED) return controls;
  const count = restoreOnly ? 0 : Number(!!onSearch) + Number(!!onGrid) + Number(mapVisible) + Number(filterVisible);
  return <div className="view-pill" style={{ "--pill-count": count } as CSSProperties} data-count={count} data-collapsed={collapsed || undefined}>{controls}</div>;
}

function ListIcon() {
  return (
    <svg className="sc-appshell view-fab-icon list-icon" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round">
      <path d="M8.5 6h12M8.5 12h12M8.5 18h12" />
      <circle cx="4" cy="6" r="1.3" fill="currentColor" stroke="none" />
      <circle cx="4" cy="12" r="1.3" fill="currentColor" stroke="none" />
      <circle cx="4" cy="18" r="1.3" fill="currentColor" stroke="none" />
    </svg>
  );
}

function GridIcon() {
  return (
    <svg className="sc-appshell view-fab-icon grid-icon" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2">
      <rect x="3" y="3" width="7" height="7" rx="1.2" />
      <rect x="14" y="3" width="7" height="7" rx="1.2" />
      <rect x="3" y="14" width="7" height="7" rx="1.2" />
      <rect x="14" y="14" width="7" height="7" rx="1.2" />
    </svg>
  );
}
