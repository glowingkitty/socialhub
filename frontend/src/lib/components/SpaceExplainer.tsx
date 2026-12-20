import type { ReactNode } from "react";
import SectionHeader from "./SectionHeader";
import type { ProfileGlyph } from "./ProfileGlyphs";
import "./SectionHeader.css";
import "./SpaceExplainer.css";

/** A space tab's explainer: icon heading, what it is for, and the one action ("Start a community"). */
export default function SpaceExplainer({ glyph, title, children, action }: { glyph: ProfileGlyph; title: string; children: ReactNode; action?: ReactNode }) {
  return (
    <section className="space-explainer" data-component="SpaceExplainer">
      <SectionHeader glyph={glyph}>{title}</SectionHeader>
      <p>{children}</p>
      {action}
    </section>
  );
}
