/**
 * Settings → Appearance → "Default maps app": Google Maps (default) or Apple Maps. Navigate lists it
 * first; the Apple app's Live Activity opens it directly. Apple: `MapsApp.swift` in SocialHubKit.
 */
import { privatePrefs } from "./secure-store";
import { observable } from "./store";

export type MapsApp = "google" | "apple";
const KEY = "socialhub-maps-app";

/** Changes in this session (the sealed prefs load after start, so the stored value is read on use). */
const chosen = observable({ value: null as MapsApp | null });

export function defaultMapsApp(): MapsApp {
  return chosen.value ?? (privatePrefs.get(KEY) === "apple" ? "apple" : "google");
}

export function setMapsApp(value: MapsApp) {
  chosen.value = value;
  privatePrefs.set(KEY, value);
}
