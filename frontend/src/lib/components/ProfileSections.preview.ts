import { createElement } from "react";
import { REFINED } from "#lib/refined";
import { SECTION_ICONS } from "#lib/refined-icons";
import Lucide from "./Lucide";

export const layout = "fill";
export default {
  tabs: ["Posts", "About me", "Both met", "Events", "Projects"], selected: "Posts", label: "Profile sections",
  title: (tab: string) => tab,
  icon: REFINED ? (tab: string) => createElement(Lucide, { name: SECTION_ICONS[tab] ?? "users", size: 24, stroke: 2.2 }) : undefined,
  select: (tab: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: tab })),
  children: (tab: string) => createElement("p", { style: { padding: "0 16px" } }, `${tab} go here.`),
};
export const variants = {
  middle: { selected: "Both met" },
  last: { selected: "Projects" },
  textOnly: { icon: undefined },
};
