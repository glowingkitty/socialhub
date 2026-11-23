import { floating } from "#lib/floating";
import Icon from "./Icon";

interface Props {
  filterId: string;
  filterVisible?: boolean;
  mapVisible?: boolean;
  mapOn: boolean;
  gridOn?: boolean;
  inert?: boolean;
  search?: string;
  onMap: () => void;
  onGrid?: () => void;
}

export default function ViewControls({
  filterId, filterVisible = true, mapVisible = true, mapOn, gridOn, inert, search, onMap, onGrid,
}: Props) {
  const filter = floating.filters[filterId];
  const active = filter?.active || !!search?.trim();
  return (
    <>
      {onGrid ? (
        <button
          type="button"
          className="sc-appshell grid-fab"
          aria-label={gridOn && !mapOn ? "Show list" : "Show grid"}
          aria-pressed={!!gridOn && !mapOn}
          inert={inert}
          onClick={onGrid}
        >
          <GridIcon />
          <ListIcon />
        </button>
      ) : null}
      <button
        type="button"
        aria-label={mapOn ? (gridOn ? "Return to grid" : "Show list") : "Show map"}
        data-map-on={mapOn || undefined}
        data-grid-return={(mapOn && gridOn) || undefined}
        aria-hidden={!mapVisible || undefined}
        inert={!mapVisible || inert}
        onClick={onMap}
        className={`sc-appshell view-fab map-fab${mapVisible ? "" : " fab-hidden"}`}
      >
        <svg className="sc-appshell view-fab-icon map-icon" width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinejoin="round">
          <path d="M2.5 5.5 8.5 3l7 2.5 6-2.5v15.5l-6 2.5-7-2.5-6 2.5z" />
          <path d="M8.5 3v15.5M15.5 5.5V21" />
        </svg>
        <ListIcon />
        {onGrid ? <GridIcon /> : null}
      </button>
      <button
        type="button"
        className={`sc-appshell filter-fab${filterVisible ? "" : " fab-hidden"}`}
        aria-label="Search and filter"
        aria-haspopup="dialog"
        aria-expanded={!!filter?.open}
        aria-controls={filterVisible ? filterId : undefined}
        popoverTarget={filterVisible ? filterId : undefined}
        aria-hidden={!filterVisible || undefined}
        inert={!filterVisible || inert}
        data-active={active || undefined}
      >
        <Icon name="filter" />
        {active ? <span className="filter-indicator" /> : null}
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
