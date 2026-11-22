import type { ReactNode } from "react";
import { useMapExpand } from "#lib/map-expand";
import type { ListSection } from "#lib/list-groups";
import "./SectionOverview.css";

interface Props {
  section: ListSection;
  /** The map's full-screen state (the shell's round map button, or a tap on the mini map). */
  expanded: boolean;
  onCollapse: () => void;
  /** The map: must render one `.map` element (the part that grows to full screen). */
  map: ReactNode;
  /** Shown over the full-screen map, below the top bar (e.g. "Friends around Berlin"). */
  mapTitle?: ReactNode;
  listLabel: string;
  listClassName?: string;
  /** The list under the map: filter panel, grouped sections (SectionList), cards. */
  children: ReactNode;
}

/**
 * The one layout of People, Posts, Events and Spaces: a mini map at the top (directly
 * interactive; a tap or the map button expands it to full screen with a clip-path
 * reveal, the same instance, no reload), and the list grouped below it. On desktop with
 * a detail panel open, the map keeps to the left column with rounded right corners.
 */
export default function SectionOverview({ section, expanded, onCollapse, map, mapTitle, listLabel, listClassName = "", children }: Props) {
  const wrap = useMapExpand(expanded, onCollapse);
  return (
    <>
      <div ref={wrap} className={["map-wrap", "section-map-wrap", expanded ? "expanded" : ""].filter(Boolean).join(" ")} data-section={section} data-component="SectionOverview">
        {map}
        {mapTitle ? (
          <div className="section-map-title" hidden={!expanded} data-component="SectionOverview">
            {mapTitle}
          </div>
        ) : null}
      </div>
      <section aria-label={listLabel} data-map-expanded={expanded || undefined} className={["section-body", listClassName].filter(Boolean).join(" ")} data-section={section} data-component="SectionOverview">
        {children}
      </section>
    </>
  );
}
