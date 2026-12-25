import { createElement } from "react";
import { events, people, spaces } from "#lib/fixtures";
import { avatarSrc, picturePlaceholder } from "#lib/media";
import Lucide from "./Lucide";

const press = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const photo = (item: { id: string }) => createElement("img", { src: picturePlaceholder(`preview/${item.id}`), alt: "" });
const action = (icon: "calendar-plus" | "check" | "bookmark", label: string, on = false) =>
  createElement("button", { type: "button", className: "item-card-action", "aria-pressed": on, onClick: press("action") }, createElement(Lucide, { key: "icon", name: icon, size: 18 }), label);
const faces = people.slice(1, 4).map(avatarSrc);

export default {
  title: events[0].title, openLabel: `View ${events[0].title}`, onOpen: press("open"), picture: photo(events[0]),
  tile: { small: "Oct", large: "23" }, meta: "18:00 · xHain", faces, people: "3 going", action: action("calendar-plus", "Join"),
};
export const variants = {
  going: { tile: { small: "Oct", large: "25" }, title: "Sunday Drawing Circle", picture: photo(events[2]), meta: "15:00 · The Open Studio", people: "Lena +1", action: action("check", "Going", true) },
  space: {
    title: spaces[2].title, openLabel: `View ${spaces[2].title}`, picture: photo(spaces[2]), meta: "Studio · 1.8 km", people: "Lena", faces: faces.slice(0, 1),
    tile: { small: createElement(Lucide, { name: "star", size: 17, filled: true }), large: "4.7", label: "Rated 4.7" }, action: action("bookmark", "Save"),
  },
  long: { title: "Offener Nachbarschaftsabend mit Reparaturwerkstatt und gemeinsamem Kochen im Hinterhof", meta: "Donnerstag, 18:00–22:30 · Gemeinschaftszentrum am alten Güterbahnhof", people: "Christopher, Marco und 12 weitere" },
  bare: { tile: undefined, faces: [], people: undefined, action: undefined },
};
