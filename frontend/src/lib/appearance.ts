import { observable } from "./store";
import { goto } from "./router";
import type { MessageKey as AnyMessageKey, MessageParams } from "#lib/i18n";
/** A message key without placeholders. */
type MessageKey = { [K in AnyMessageKey]: MessageParams[K] extends undefined ? K : never }[AnyMessageKey];

export type AppearancePreference = "light" | "dark" | "system";
export type EffectiveAppearance = "light" | "dark";
/** Labels are message keys, translated where they show (Settings → Appearance). */
export const appearanceOptions: readonly { value: AppearancePreference; labelKey: MessageKey }[] = [
  { value: "light", labelKey: "settings.appearanceLight" },
  { value: "dark", labelKey: "settings.appearanceDark" },
  { value: "system", labelKey: "settings.appearanceSystem" },
];
export const appearance = observable<{
  preference: AppearancePreference;
  effective: EffectiveAppearance;
  initialized: boolean;
}>({ preference: "system", effective: "light", initialized: false });
const key = "socialhub-appearance";
let media: MediaQueryList | null = null;
let queryPreference: AppearancePreference | null = null;
function preference(value: string | null): AppearancePreference | null {
  return value === "light" || value === "dark" || value === "system"
    ? value
    : null;
}
function stored(): AppearancePreference | null {
  try {
    return preference(localStorage.getItem(key));
  } catch {
    return null;
  }
}
function apply(value: AppearancePreference, persist = false) {
  appearance.preference = value;
  const systemDark =
    media?.matches ?? window.matchMedia("(prefers-color-scheme: dark)").matches;
  const effective =
    value === "system" ? (systemDark ? "dark" : "light") : value;
  appearance.effective = effective;
  document.documentElement.dataset.theme = effective;
  document.documentElement.dataset.appearance = value;
  if (persist) {
    try {
      localStorage.setItem(key, value);
    } catch {
      /* The current appearance still applies when browser storage is unavailable. */
    }
  }
}
/** URL choices win; otherwise retain a saved choice, with System as the initial default. */
export function syncAppearanceUrl(requested: string | null) {
  if (typeof window === "undefined") return;
  queryPreference = preference(requested);
  apply(queryPreference ?? stored() ?? "system", queryPreference !== null);
}
/** Install live System appearance updates for the layout lifetime. */
export function initAppearance(requested: string | null) {
  if (typeof window === "undefined") return () => {};
  media = window.matchMedia("(prefers-color-scheme: dark)");
  syncAppearanceUrl(requested);
  appearance.initialized = true;
  const systemChanged = () => {
    if (appearance.preference === "system") apply("system");
  };
  const storageChanged = (event: StorageEvent) => {
    if (event.key === key && !queryPreference)
      apply(preference(event.newValue) ?? "system");
  };
  media.addEventListener("change", systemChanged);
  window.addEventListener("storage", storageChanged);
  const observed = media;
  return () => {
    observed.removeEventListener("change", systemChanged);
    window.removeEventListener("storage", storageChanged);
    appearance.initialized = false;
  };
}
/** Change only the appearance query; keep the current section, pane and all other URL state. */
export function setAppearance(value: string) {
  if (typeof window === "undefined") return;
  const selected = preference(value);
  if (!selected) return;
  queryPreference = selected;
  apply(selected, true);
  const url = new URL(window.location.href);
  url.searchParams.set("theme", selected);
  void goto(url.pathname + url.search + url.hash, {
    state: {},
    shallow: true,
    replace: true,
    reset: false,
  });
}
// Apply a remembered appearance before the layout mounts, avoiding a light first frame on dark pages.
if (typeof window !== "undefined")
  syncAppearanceUrl(new URL(window.location.href).searchParams.get("theme"));
