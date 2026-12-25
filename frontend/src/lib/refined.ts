/**
 * The switch for the refined design (docs/ui/refined, Marco, 25 Dec 2026). Off by default
 * everywhere. `?design=refined` turns it on and `?design=current` off; the choice is remembered in
 * this browser. It is read once, before the first frame: a page never changes design while open.
 * Styles hang on `<html data-design="refined">`, markup on `REFINED`.
 */
export type Design = "refined" | "current";
const KEY = "socialhub-design";

function known(value: string | null | undefined): Design | null {
  return value === "refined" || value === "current" ? value : null;
}

/** The link's choice wins and is remembered; then the remembered one; else today's design. */
export function chooseDesign(search: string, storage?: Pick<Storage, "getItem" | "setItem" | "removeItem">): Design {
  const asked = known(new URLSearchParams(search).get("design"));
  try {
    if (asked === "refined") storage?.setItem(KEY, asked);
    else if (asked) storage?.removeItem(KEY);
    return asked ?? known(storage?.getItem(KEY)) ?? "current";
  } catch {
    // Browser storage is unavailable: the link still applies to this page.
    return asked ?? "current";
  }
}

function browserStorage() {
  try {
    return window.localStorage;
  } catch {
    return undefined;
  }
}

export const REFINED = typeof window !== "undefined" && chooseDesign(window.location.search, browserStorage()) === "refined";
if (REFINED) document.documentElement.dataset.design = "refined";
