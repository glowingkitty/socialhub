/**
 * What a tap on "You met here …" does (refined design): the page of the event or space it is, else
 * the place in the maps app. Changing it is the pencil's job (MetSheet).
 */
import { useEffect } from "react";
import { backend } from "./backend";
import { demo } from "./demo";
import { t } from "./i18n";
import { metTarget } from "./met-default";
import { openPanel } from "./panels";
import { mapsHref } from "./places";
import { REFINED } from "./refined";
import type { EventItem, MeetingPlace, SpaceItem } from "./types";

/** `label` says what the tap does, for screen readers. */
export type MetOpening = { label: string } & ({ href: string } | { onOpen: () => void });

export function metOpening(place: MeetingPlace | null | undefined, events: EventItem[] = demo.events, spaces: SpaceItem[] = demo.spaces): MetOpening | undefined {
  if (!place) return undefined;
  const target = metTarget(place, events, spaces);
  if (target) return { label: t(target.kind === "event" ? "places.metOpenEvent" : "places.metOpenSpace"), onOpen: () => void openPanel(target) };
  const name = place.name.trim() || place.city?.trim() || "";
  // "Online" is no place on a map.
  if (!name || (name.toLowerCase() === "online" && typeof place.latitude !== "number")) return undefined;
  const label = [...new Set([name, place.address, place.city].filter(Boolean))].join(", ");
  return { label: t("people.a11yOpenInMaps", { place: name }), href: mapsHref({ label, latitude: place.latitude, longitude: place.longitude }) };
}

/** `metOpening` for a page that uses the store; loads the lists of events and spaces once when this device has none yet. */
export function useMetOpening(place: MeetingPlace | null | undefined): MetOpening | undefined {
  const wanted = REFINED && !!place;
  useEffect(() => {
    if (!wanted) return;
    if (!demo.spaces.length) void backend().spaces?.refresh().catch(() => undefined);
    if (!demo.events.length) void backend().events?.refresh().catch(() => undefined);
  }, [wanted]);
  return wanted ? metOpening(place) : undefined;
}
