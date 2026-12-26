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
export default function SectionFilter({ filterId, query, label, map }: {
  filterId: string;
  query?: string;
  /** Names the group for a screen reader ("Profile post views"). */
  label: string;
  /** While the section shows its map: the way back to the list. */
  map?: { on: boolean; close: () => void };
}) {
  const filter = floating.filters[filterId];
  return <div className="section-filter" role="group" aria-label={label} data-component="SectionFilter">
    {map?.on ? <RoundButton icon="x" label={t("a11y.hideMap")} aria-pressed onClick={map.close} /> : null}
    <RoundButton icon="funnel" iconSize={21} label={t("a11y.searchAndFilter")} aria-haspopup="dialog" aria-expanded={!!filter?.open} aria-controls={filterId} popoverTarget={filterId}
      data-active={filter?.active || !!query?.trim() || undefined} aria-description={filter?.count ? t("a11y.activeFilters", { count: filter.count }) : undefined} />
  </div>;
}

/** The section's other views, inside its filter sheet. Choosing one closes the sheet. */
export function SectionViews({ filterId, grid, onGrid, onMap }: { filterId: string; grid: boolean; onGrid: () => void; onMap: () => void }) {
  const view = { type: "button", className: "button outline", popoverTarget: filterId, popoverTargetAction: "hide" } as const;
  return <div className="section-views">
    <button {...view} onClick={onGrid}><Lucide name={grid ? "text" : "layout-grid"} size={20} />{t(grid ? "a11y.showList" : "a11y.showGrid")}</button>
    <button {...view} onClick={onMap}><Lucide name="map" size={20} />{t("a11y.showMap")}</button>
  </div>;
}
