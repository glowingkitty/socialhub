/**
 * The switch for the refined design (docs/ui/refined, Marco, 25 Dec 2026). On by default.
 * `?design=current` shows the earlier design and `?design=refined` the new one again; the choice is
 * remembered in this browser. It is read once, before the first frame: a page never changes design
 * while open. `VITE_SOCIALHUB_DESIGN` sets the default of a build: the screen tests written for the
 * earlier design run with `current` (playwright.config.ts).
 * Styles hang on `<html data-design="refined">`, markup on `REFINED`.
 */
export type Design = "refined" | "current";
const KEY = "socialhub-design";

function known(value: string | null | undefined): Design | null {
  return value === "refined" || value === "current" ? value : null;
}

const DEFAULT: Design = known(import.meta.env?.VITE_SOCIALHUB_DESIGN) ?? "refined";

/** The link's choice wins and is remembered; then the remembered one; else the build's default. */
export function chooseDesign(search: string, storage?: Pick<Storage, "getItem" | "setItem">, fallback: Design = DEFAULT): Design {
  const asked = known(new URLSearchParams(search).get("design"));
  try {
    if (asked) storage?.setItem(KEY, asked);
    return asked ?? known(storage?.getItem(KEY)) ?? fallback;
  } catch {
    // Browser storage is unavailable: the link still applies to this page.
    return asked ?? fallback;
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
