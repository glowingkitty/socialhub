/**
 * The one section heading: an icon in an accent circle and the title. Every heading in
 * SocialHub's profile and form screens uses it (AGENTS.md "Design rules"); the icon is required.
 * Native twin: SectionHeader.swift.
 */
import type { ReactNode } from "react";
import Glyph, { type ProfileGlyph } from "./ProfileGlyphs";
import "./SectionHeader.css";

interface Props {
  glyph: ProfileGlyph;
  children: ReactNode;
  id?: string;
  /** Heading level, default 3. */
  level?: 2 | 3;
}

export default function SectionHeader({ glyph, children, id, level = 3 }: Props) {
  const Tag = `h${level}` as "h2" | "h3";
  return (
    <Tag className="section-header" id={id} data-component="SectionHeader">
      <span className="section-glyph" aria-hidden="true"><Glyph name={glyph} size={18} /></span>
      {children}
    </Tag>
  );
}
