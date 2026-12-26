import { floating } from "#lib/floating";
import { t } from "#lib/i18n";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import "./SectionFilter.css";

/** Fewer entries than this are seen at a glance: nothing to filter. */
export const FILTER_FROM = 5;

/**
 * The filter button of one section on an opened page (a person's posts, a space's events). It stands
 * in the page above its own list, so it covers nothing and stays where it is while the page moves.
 * Search, grid and map of the main lists never show on an opened page.
 */
export default function SectionFilter({ filterId, query, label, few, map }: {
  filterId: string;
  query?: string;
  /** Names the group for a screen reader ("Profile post views"). */
  label: string;
  /** Too few entries to filter. The map then has a button for the keyboard and screen readers alone. */
  few?: boolean;
  /** While the section shows its map: the way back to the list. */
  map?: { on: boolean; set: (on: boolean) => void };
}) {
  const filter = floating.filters[filterId];
  // A filter that is on keeps its button, or nobody could take it off again.
  const narrowed = !!filter?.active || !!query?.trim();
  const filters = !few || narrowed;
  if (!filters && !map) return null;
  return <div className="section-filter" data-hidden={!filters && !map?.on || undefined} role="group" aria-label={label} data-component="SectionFilter">
    {map && (map.on || !filters) ? <RoundButton icon={map.on ? "x" : "map"} label={t(map.on ? "a11y.hideMap" : "a11y.showMap")} aria-pressed={map.on} onClick={() => map.set(!map.on)} /> : null}
    {filters ? <RoundButton icon="funnel" iconSize={21} label={t("a11y.searchAndFilter")} aria-haspopup="dialog" aria-expanded={!!filter?.open} aria-controls={filterId} popoverTarget={filterId}
      data-active={narrowed || undefined} aria-description={filter?.count ? t("a11y.activeFilters", { count: filter.count }) : undefined} /> : null}
  </div>;
}

/** The section's other views, inside its filter sheet. Choosing one closes the sheet. */
export function SectionViews({ filterId, grid, onGrid, onMap }: { filterId: string; grid?: boolean; onGrid?: () => void; onMap: () => void }) {
  const view = { type: "button", className: "button outline", popoverTarget: filterId, popoverTargetAction: "hide" } as const;
  return <div className="section-views">
    {onGrid ? <button {...view} onClick={onGrid}><Lucide name={grid ? "text" : "layout-grid"} size={20} />{t(grid ? "a11y.showList" : "a11y.showGrid")}</button> : null}
    <button {...view} onClick={onMap}><Lucide name="map" size={20} />{t("a11y.showMap")}</button>
  </div>;
}
