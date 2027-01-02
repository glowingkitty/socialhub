/**
 * The switch for Home (docs/specs/home.md), off until web and Apple go live together.
 * `?home=on` shows it and `?home=off` the tabs as they are; the choice is remembered in this
 * browser and read once, before the first frame. `VITE_SOCIALHUB_HOME=on` turns it on for a build.
 * Home exists in the refined design only.
 */
import { REFINED } from "../refined";

const KEY = "socialhub-home";
const known = (value: string | null | undefined) => (value === "on" || value === "off" ? value : null);

export function chooseHome(search: string, storage: Pick<Storage, "getItem" | "setItem"> | undefined, fallback: boolean): boolean {
  const asked = known(new URLSearchParams(search).get("home"));
  let kept: string | null = null;
  try {
    if (asked) storage?.setItem(KEY, asked);
    kept = known(storage?.getItem(KEY));
  } catch { /* Browser storage is unavailable: the link still applies to this page. */ }
  const choice = asked ?? kept;
  return choice ? choice === "on" : fallback;
}

function storage() {
  try { return window.localStorage; } catch { return undefined; }
}
export const HOME = typeof window !== "undefined" && REFINED && chooseHome(window.location.search, storage(), import.meta.env?.VITE_SOCIALHUB_HOME === "on");

/** The tabs of the bar, first one first. With Home, all posts are one tap away from it. */
export const TABS = HOME
  ? (["home", "people", "events", "spaces", "chats"] as const)
  : (["people", "posts", "events", "spaces", "chats"] as const);
