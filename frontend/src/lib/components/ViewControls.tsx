import { floating } from "#lib/floating";
import { useContext, useEffect, useLayoutEffect, useRef, useState } from "react";
import { hasBlockingSurface, ViewChromeContext } from "#lib/view-chrome";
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
  initiallyCollapsed?: boolean;
  restoreOnly?: boolean;
  sectionCollapse?: { collapsed: boolean; collapse: () => void };
}

export default function ViewControls({
  filterId, onMap, filterVisible = true, mapVisible = !!onMap, mapOn, gridOn, inert, search, onGrid, initiallyCollapsed = false, restoreOnly = false,
  sectionCollapse,
}: Props) {
  const filter = floating.filters[filterId];
  const chrome = useContext(ViewChromeContext);
  const blocked = chrome?.blocked ?? false;
  const hideChrome = chrome?.hide;
  const active = filter?.active || !!search?.trim();
  const [collapsedFor, setCollapsedFor] = useState(initiallyCollapsed ? filterId : "");
  const handle = useRef<HTMLButtonElement>(null);
  const filterButton = useRef<HTMLButtonElement>(null);
  const previousScope = useRef(filterId);
  const canCollapse = mapVisible || (restoreOnly && chrome?.canHide);
  const collapsed = canCollapse && !blocked && (sectionCollapse?.collapsed ?? (collapsedFor === filterId));
  const collapseSection = sectionCollapse?.collapse;
  const tracking = canCollapse && !collapsed && !inert && !filter?.open && !blocked;

  useEffect(() => {
    if (previousScope.current === filterId) return;
    previousScope.current = filterId;
    setCollapsedFor("");
  }, [filterId]);

  useEffect(() => { if (blocked) setCollapsedFor(""); }, [blocked]);
  const locallyCollapsed = collapsed && !sectionCollapse;
  // `initiallyCollapsed` (previews) starts collapsed even at the top; it reopens on the next scroll
  // to the top or a tap, like a collapse made by scrolling.
  const startCollapsed = useRef(initiallyCollapsed);
  useEffect(() => {
    if (!locallyCollapsed) return;
    const pane = handle.current?.closest<HTMLElement>(".context-pane");
    const target = pane ?? window;
    const check = () => {
      if ((pane?.scrollTop ?? window.scrollY) <= 1) setCollapsedFor("");
    };
    target.addEventListener("scroll", check, { passive: true });
    if (!startCollapsed.current) check();
    startCollapsed.current = false;
    return () => target.removeEventListener("scroll", check);
  }, [locallyCollapsed]);

  useLayoutEffect(() => {
    if (!tracking) return;
    const pane = handle.current?.closest<HTMLElement>(".context-pane");
    const scrollTarget = pane ?? window;
    const offset = () => pane?.scrollTop ?? window.scrollY;
    let lastOffset = offset();
    let baseline = lastOffset;
    let intentUntil = 0;
    function intent(event: Event) {
      const target = event.target;
      if (innerWidth <= 260 || !(target instanceof Element) || hasBlockingSurface()) return;
      if (pane ? !pane.contains(target) : target.closest(".context-pane")) return;
      if (event instanceof WheelEvent && (!event.deltaY || event.ctrlKey || event.metaKey)) return;
      if (event instanceof KeyboardEvent && (
        !["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Home", "End", " "].includes(event.key) ||
        target.closest("input, textarea, select, [contenteditable]") ||
        (event.key === " " && target.closest("button, a"))
      )) return;
      if (performance.now() > intentUntil) baseline = lastOffset;
      intentUntil = performance.now() + 450;
    }
    function scroll() {
      lastOffset = offset();
      if (performance.now() > intentUntil || lastOffset - baseline < 16 || hasBlockingSurface()) return;
      if (collapseSection) collapseSection();
      else {
        setCollapsedFor(filterId);
        hideChrome?.();
      }
    }
    const inputEvents = ["wheel", "touchmove", "keydown"];
    for (const name of inputEvents) document.addEventListener(name, intent, { capture: true, passive: true });
    scrollTarget.addEventListener("scroll", scroll, { passive: true });
    return () => {
      for (const name of inputEvents) document.removeEventListener(name, intent, true);
      scrollTarget.removeEventListener("scroll", scroll);
    };
  }, [collapseSection, filterId, hideChrome, tracking]);

  return (
    <>
      {!restoreOnly && <>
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
          <GridIcon />
          <ListIcon />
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
        <svg className="sc-appshell view-fab-icon map-icon" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinejoin="round">
          <path d="M2.5 5.5 8.5 3l7 2.5 6-2.5v15.5l-6 2.5-7-2.5-6 2.5z" />
          <path d="M8.5 3v15.5M15.5 5.5V21" />
        </svg>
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
        <Icon name="filter" />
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
        <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <path d="m6 15 6-6 6 6" strokeLinejoin="round" />
        </svg>
      </button>
    </>
  );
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
