import { useId, type CSSProperties, type ReactNode } from "react";
import type { LucideName } from "./Lucide";
import SectionHeader from "./SectionHeader";

/** One part of Home: round icon, heading, and its cards across `span` of the page's columns. */
export function HomeSection({ icon, title, span, columns, rows, pair, children }: {
  icon: LucideName; title: string; span: number; columns: number; /** Lines under each other. */ rows?: boolean; /** Two beside each other on a phone. */ pair?: boolean; children: ReactNode;
}) {
  const id = useId();
  const across = Math.min(span, columns);
  return <section className="home-section" aria-labelledby={id} style={{ gridColumn: `span ${across}` }} data-component="HomeSection">
    <SectionHeader level={2} icon={icon} id={id}>{title}</SectionHeader>
    <div className={rows ? "home-rows" : "home-cards"} style={{ "--across": pair && columns === 1 ? 2 : across } as CSSProperties}>{children}</div>
  </section>;
}
