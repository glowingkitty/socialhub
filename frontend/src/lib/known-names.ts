/**
 * Names of saved spaces and joined events, for on-device summaries and name correction.
 * Read from this device's state; never sent anywhere. Apple: SocialHubKit/KnownNames.swift.
 */
import { demo } from "./demo";
import { upcomingJoined } from "./joined";

export interface KnownNames { spaces: string[]; events: string[] }
const MAX = 50;
const names = (titles: string[]) => [...new Set(titles.map((title) => title.trim()).filter(Boolean))].slice(0, MAX);

export function knownNames(now = Date.now()): KnownNames {
  return {
    spaces: names(demo.spaces.filter((space) => space.saved && !space.dummy).map((space) => space.title)),
    events: names(upcomingJoined(demo.events, now).map((event) => event.title)),
  };
}
