import type { ButtonHTMLAttributes, ReactNode } from "react";
import Lucide, { type LucideName } from "./Lucide";
import RoundButton from "./RoundButton";
import "./ActionRow.css";

type Action = { icon: LucideName; label: string; filled?: boolean;
  /** The full name where the short word alone says too little ("Create event" for "Create"); it contains the word. */
  name?: string } & Omit<ButtonHTMLAttributes<HTMLButtonElement>, "children" | "aria-label">;

/** The one main button of a screen or sheet: an icon and a short word on the accent colour. */
export function MainButton({ icon, label, name, filled, className, ...props }: Action) {
  return <button type="button" aria-label={name} {...props} className={["main-button", className].filter(Boolean).join(" ")} data-component="ActionRow">
    <Lucide name={icon} size={21} filled={filled} /><span>{label}</span>
  </button>;
}

interface Props {
  /** The round button on the left; a menu trigger can be passed as a finished element. */
  start?: Action | ReactNode;
  main: Action;
  end?: Action | ReactNode;
}

const isAction = (value: Props["start"]): value is Action => !!value && typeof value === "object" && "icon" in value;
const side = (value: Props["start"]) => isAction(value)
  ? <RoundButton tone="soft" size={60} iconSize={28} {...value} />
  : value;

/** The refined design's three-button row: the main action between two round ones. */
export default function ActionRow({ start, main, end }: Props) {
  return <div className="action-row" data-component="ActionRow">{side(start)}<MainButton {...main} />{side(end)}</div>;
}
