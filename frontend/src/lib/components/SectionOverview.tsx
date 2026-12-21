import { useEffect, useRef, type ReactNode } from "react";
import { useMapExpand } from "#lib/map-expand";
import { t } from "#lib/i18n";
import { reducedMotion } from "#lib/motion";
import type { ListSection } from "#lib/list-groups";
import "./SectionOverview.css";

export interface MapLocationFilter {
  ids: ReadonlySet<string>;
  name?: string;
}

export function mapLocationFilter(ids: string[], names: (string | undefined)[]): MapLocationFilter {
  const name = names[0]?.trim();
  return { ids: new Set(ids), name: name && names.every(value => value?.trim() === name) ? name : undefined };
}

interface Props {
  section: ListSection;
  /** The map's full-screen state (the shell's round map button, or a tap on the mini map). */
  expanded: boolean;
  onCollapse: () => void;
  /** The map: must render one `.map` element (the part that grows to full screen). */
  map: ReactNode;
  /**
   * Events and Spaces: a mini map at the top of the list (directly interactive; a tap or
   * the map button grows it to full screen). People and Posts: no mini map; the map button
   * fades the full map in (it mounts on first use and stays mounted, so no reload).
   */
  mini?: boolean;
  /** A map in a profile detail pane takes Escape before the pane closes. */
  inProfile?: boolean;
  listLabel: string;
  listClassName?: string;
  locationFilter?: { name?: string; clear: () => void };
  /** The list: filter panel, grouped sections (SectionList), cards. */
  children: ReactNode;
}

/**
 * The shared layout of People, Posts, Events and Spaces: the map (mini on top, or only on
 * demand) and the grouped list below it. On desktop with a detail panel open, the map
 * keeps to the left column with rounded right corners.
 */
export default function SectionOverview({ section, expanded, onCollapse, map, mini = true, inProfile = false, listLabel, listClassName = "", locationFilter, children }: Props) {
  const wrap = useMapExpand(expanded, onCollapse, !mini, inProfile);
  const opened = useRef(false);
  const placeChip = useRef<HTMLButtonElement>(null);
  if (expanded) opened.current = true;
  useEffect(() => {
    if (!inProfile || !expanded) return;
    wrap.current?.closest(".profile-page")?.querySelector(".tabs")?.scrollIntoView({
      block: "start",
      behavior: reducedMotion() ? "instant" : "smooth",
    });
  }, [expanded, inProfile, wrap]);
  useEffect(() => {
    if (!expanded && locationFilter) {
      wrap.current?.closest("[data-scroll-owner]")?.scrollTo({ top: 0 });
      placeChip.current?.focus({ preventScroll: true });
    }
  }, [expanded, locationFilter?.name, !!locationFilter, wrap]);
  return (
    <>
      <div
        ref={wrap}
        className={["map-wrap", "section-map-wrap", mini ? "" : "no-mini", expanded ? "expanded" : ""].filter(Boolean).join(" ")}
        data-location-filter={!!locationFilter || undefined}
        data-section={section}
        data-component="SectionOverview"
      >
        {mini || opened.current ? map : null}
        {inProfile && expanded && (
          <button type="button" className="button outline profile-map-close" onClick={onCollapse}
            aria-label={t("a11y.hideMap")}>
            <span aria-hidden="true">×</span>
          </button>
        )}
      </div>
      <section aria-label={listLabel} data-map-expanded={expanded || undefined} className={["section-body", listClassName].filter(Boolean).join(" ")} data-section={section} data-component="SectionOverview">
        {locationFilter && !expanded && <div className="map-location-filter">
          <button ref={placeChip} type="button" className="button outline" onClick={locationFilter.clear}
            aria-label={t("places.removeLocationFilter", { place: locationFilter.name ?? t("places.thisLocation") })}>
            {locationFilter.name ? t("places.atLocation", { place: locationFilter.name }) : t("places.atThisLocation")}
            <span aria-hidden="true">×</span>
          </button>
        </div>}
        {children}
      </section>
    </>
  );
}
