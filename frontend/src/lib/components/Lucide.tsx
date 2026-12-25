import { createElement } from "react";
import { LUCIDE, type LucideName } from "#lib/design/generated/lucide";

export type { LucideName };

interface Props {
  name: LucideName;
  size?: number;
  /** Line width in the icon's 24-unit box, as the boards draw it. */
  stroke?: number;
  filled?: boolean;
  className?: string;
  /** The action an ActionIcon stands for. */
  "data-action-icon"?: string;
}

/** A Lucide icon as the refined design's boards draw it. Decorative: the control carries the name. */
export default function Lucide({ name, size = 22, stroke = 2, filled = false, className, "data-action-icon": action }: Props) {
  return <svg className={className} viewBox="0 0 24 24" width={size} height={size} fill={filled ? "currentColor" : "none"} stroke="currentColor"
    strokeWidth={stroke} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" data-lucide={name} data-action-icon={action}
    data-directional={/^(chevron|arrow)-(left|right)$/.test(name) || undefined}>
    {LUCIDE[name].map(([tag, attributes], index) => createElement(tag, { key: index, ...attributes }))}
  </svg>;
}
