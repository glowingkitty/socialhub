/**
 * "Hide AI-generated media" (owner request, 29 Nov 2026): a Posts filter that hides posts whose
 * media carry the AI label, in the Posts section and in every profile's Posts tab, in list, grid
 * and map views. It works only from the labels already on posts (public media checked by the
 * server): encrypted posts are never checked, so nothing is guessed and they are never hidden.
 *
 * The choice is remembered on this device and, for accounts, in the private settings record
 * (end-to-end encrypted, synced to the account's other devices).
 */
import { backend } from "./backend";
import { observable } from "./store";

const KEY = "socialhub-hide-ai-media";

function stored(): boolean {
  try {
    return localStorage.getItem(KEY) === "1";
  } catch {
    return false;
  }
}

export const aiFilter = observable({ hide: typeof window === "undefined" ? false : stored() });

/** Turn the filter on or off: this device at once, the account's other devices through the sync. */
export function setHideAiMedia(hide: boolean) {
  aiFilter.hide = hide;
  try {
    if (hide) localStorage.setItem(KEY, "1");
    else localStorage.removeItem(KEY);
  } catch {
    /* This visit only. */
  }
  void backend().preferences?.set("hide_ai_media", hide).catch(() => {});
}

/** After signing in: the account's synced choice wins over this device's. */
export async function syncAiFilter() {
  const prefs = await backend().preferences?.get().catch(() => null);
  if (!prefs || typeof prefs.hide_ai_media !== "boolean") return;
  aiFilter.hide = prefs.hide_ai_media;
  try {
    if (aiFilter.hide) localStorage.setItem(KEY, "1");
    else localStorage.removeItem(KEY);
  } catch {
    /* This visit only. */
  }
}

export { hasAiMedia, hiddenAiText, withoutAiMedia } from "./ai-filter-rules";
