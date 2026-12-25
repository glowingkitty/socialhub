import type { ComponentProps, ReactNode } from "react";
import Lucide, { type LucideName } from "./Lucide";
import "./RoundButton.css";

type Props = Omit<ComponentProps<"button">, "aria-label" | "children"> & {
  icon: LucideName;
  /** An icon Lucide doesn't have, shown instead of `icon` (the filled people of "Met"). */
  art?: ReactNode;
  /** What it does; the icon alone says nothing to a screen reader. */
  label: string;
  /** `raised` on the page, `surface` over pictures, `soft` beside a main button, `primary` for the one main action. */
  tone?: "raised" | "surface" | "soft" | "primary";
  /** Diameter in pixels: 44 by default, 48 in the top bar, 60 in the three-button row. */
  size?: number;
  iconSize?: number;
  stroke?: number;
  filled?: boolean;
  /** Over scrolling content: the only round buttons with a shadow. */
  floating?: boolean;
};

/** The refined design's round icon button (docs/ui/refined, `rnd`). */
export default function RoundButton({ icon, art, label, tone = "raised", size = 44, iconSize = Math.round(size * .46), stroke, filled, floating, className, style, ...props }: Props) {
  return <button type="button" title={label} {...props} aria-label={label} className={["round-button", tone, floating ? "floating" : "", className].filter(Boolean).join(" ")}
    style={{ ...style, width: size, height: size }} data-component="RoundButton">
    {art ?? <Lucide name={icon} size={iconSize} stroke={stroke} filled={filled} />}
  </button>;
}
