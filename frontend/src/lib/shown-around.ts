/**
 * Where Posts, Events and Spaces start on this device: the place chosen in "Where are you"
 * (docs/specs/people-location.md), like People. Its coarse point stands in for cities whose centre
 * the app doesn't know. For ordering, distances and maps on this device only: never put it, or
 * anything made from it, into a request (requests keep using `circleContext`).
 */
import { circleContext } from "./circles";
import { demo } from "./demo";
import { locatedMe, ownLocation } from "./own-location";
import { knownCity } from "./places";
import type { GeoPoint } from "./types";

export interface Around { city: string; point?: GeoPoint }

export function shownAround(): Around {
  const me = locatedMe(demo.me);
  // A home city only people you've met see counts here too: it stays on this device.
  const city = circleContext(me.homeCity?.trim() ? me : { ...me, homeCity: me.privateHomeCity }).city;
  const chosen = ownLocation.current;
  return { city, point: knownCity(city) ?? (chosen?.city === city ? chosen.point : undefined) };
}
