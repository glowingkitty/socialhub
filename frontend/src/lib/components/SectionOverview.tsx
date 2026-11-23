import { useEffect, useRef, type ReactNode } from "react";
import { useMapExpand } from "#lib/map-expand";
import { reducedMotion } from "#lib/motion";
import type { ListSection } from "#lib/list-groups";
import "./SectionOverview.css";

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
  /** The list: filter panel, grouped sections (SectionList), cards. */
  children: ReactNode;
}

/**
 * The shared layout of People, Posts, Events and Spaces: the map (mini on top, or only on
 * demand) and the grouped list below it. On desktop with a detail panel open, the map
 * keeps to the left column with rounded right corners.
 */
export default function SectionOverview({ section, expanded, onCollapse, map, mini = true, inProfile = false, listLabel, listClassName = "", children }: Props) {
  const wrap = useMapExpand(expanded, onCollapse, !mini, inProfile);
  const opened = useRef(false);
  if (expanded) opened.current = true;
  useEffect(() => {
    if (!inProfile || !expanded) return;
    wrap.current?.closest(".profile-page")?.querySelector(".tabs")?.scrollIntoView({
      block: "start",
      behavior: reducedMotion() ? "instant" : "smooth",
    });
  }, [expanded, inProfile, wrap]);
  return (
    <>
      <div
        ref={wrap}
        className={["map-wrap", "section-map-wrap", mini ? "" : "no-mini", expanded ? "expanded" : ""].filter(Boolean).join(" ")}
        data-section={section}
        data-component="SectionOverview"
      >
        {mini || opened.current ? map : null}
      </div>
      <section aria-label={listLabel} data-map-expanded={expanded || undefined} className={["section-body", listClassName].filter(Boolean).join(" ")} data-section={section} data-component="SectionOverview">
        {children}
      </section>
    </>
  );
}
