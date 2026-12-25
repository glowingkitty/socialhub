/**
 * The one section heading: an icon in an accent circle and the title. Every heading in
 * SocialHub's profile and form screens uses it (AGENTS.md "Design rules"); the icon is required.
 * Native twin: SectionHeader.swift.
 */
import type { ReactNode } from "react";
import type { LucideName } from "#lib/design/generated/lucide";
import Glyph, { type ProfileGlyph } from "./ProfileGlyphs";
import Lucide from "./Lucide";
import "./SectionHeader.css";

type Props = ({ glyph: ProfileGlyph; icon?: undefined } | { icon: LucideName; glyph?: undefined }) & {
  children: ReactNode;
  id?: string;
  /** Heading level, default 3. */
  level?: 2 | 3;
  /** `large`: a bigger icon and title, for landing-style pages (Learn more). */
  size?: "regular" | "large";
  /** A small quiet line above the title ("Events nearby" over "Berlin"). */
  kicker?: ReactNode;
}

export default function SectionHeader({ glyph, icon, children, id, level = 3, size = "regular", kicker }: Props) {
  const Tag = `h${level}` as "h2" | "h3";
  return (
    <Tag className={size === "large" ? "section-header large" : "section-header"} id={id} data-component="SectionHeader">
      <span className="section-glyph" aria-hidden="true">{icon ? <Lucide name={icon} size={size === "large" ? 30 : 22} /> : <Glyph name={glyph!} size={size === "large" ? 30 : 22} />}</span>
      {kicker ? <span className="section-titles"><span className="section-kicker">{kicker}</span>{" "}{children}</span> : children}
    </Tag>
  );
}
