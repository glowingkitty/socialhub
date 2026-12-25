/**
 * The one audience icon language (owner decision, 29 Nov 2026), used everywhere who-can-see or a
 * connection level is shown: the post composer and audience picker, the author's post icons,
 * profiles (Met / Close friend), events, projects and the People and Posts filters.
 *   GLOBE = Public / Everyone · PEOPLE (two persons) = Met · STAR = Close friends.
 * The refined design draws a filled heart for close friends instead of the star.
 * Apple: `AudienceIcon` in SocialHubKit (same mapping).
 */
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";

export type AudienceKind = "public" | "met" | "close";

export const AUDIENCE_ICON: Record<AudienceKind, "globe" | "people" | "star"> = {
  public: "globe",
  met: "people",
  close: "star",
};

export const isAudienceKind = (value: string): value is AudienceKind => value in AUDIENCE_ICON;

export default function AudienceIcon({ kind, size = 18, className, external }: { kind: AudienceKind; size?: number; className?: string; external?: boolean }) {
  // The badge "also posted elsewhere" has no Lucide counterpart: that globe keeps its drawing.
  if (REFINED && !(kind === "public" && external)) return (
    <span className={["audience-icon", className].filter(Boolean).join(" ")} data-audience-icon={AUDIENCE_ICON[kind]} style={{ display: "inline-flex" }}>
      <Lucide name={kind === "public" ? "globe" : kind === "met" ? "users" : "heart"} size={size} filled={kind === "close"} />
    </span>
  );
  const common = {
    width: size, height: size, viewBox: "0 0 18 18", "aria-hidden": true as const, fill: "none", stroke: "currentColor",
    strokeWidth: 1.5, strokeLinecap: "round" as const, strokeLinejoin: "round" as const,
    className: ["audience-icon", className].filter(Boolean).join(" "), "data-audience-icon": AUDIENCE_ICON[kind],
  };
  if (kind === "public") return (
    <svg {...common}><circle cx="9" cy="9" r="7" /><path d="M2 9h14M9 2c2 2.2 2.8 4.5 2.8 7S11 13.8 9 16C7 13.8 6.2 11.5 6.2 9S7 4.2 9 2Z" />{external && <g><circle cx="14" cy="14" r="3.5" fill="var(--surface)" /><path d="M12.5 14h3m-1.5-1.5v3" strokeWidth="1.2" /></g>}</svg>
  );
  if (kind === "met") return (
    <svg {...common}>
      <circle cx="6.5" cy="6" r="2.6" /><path d="M1.8 15c.4-2.8 2.3-4.4 4.7-4.4s4.3 1.6 4.7 4.4" />
      <circle cx="12.6" cy="6.6" r="2.2" /><path d="M12.4 10.6c2 .1 3.4 1.6 3.8 4.4" />
    </svg>
  );
  return <svg {...common}><path d="m9 1.8 2.2 4.6 5 .7-3.6 3.5.9 5L9 13.2l-4.5 2.4.9-5L1.8 7.1l5-.7Z" /></svg>;
}
