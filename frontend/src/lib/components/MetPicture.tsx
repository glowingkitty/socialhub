import { demo } from "#lib/demo";
import { pictureSrc } from "#lib/media";
import { t } from "#lib/i18n";
import type { MeetingPlace } from "#lib/types";
import MapPreview from "./MapPreview";
import PlaceKindPicture from "./PlaceKindPicture";

/** The picture of the event or space a place is, when it is one and has one. */
export function metPhoto(place: MeetingPlace): string | undefined {
  const event = place.eventId ? demo.events.find(({ id }) => id === place.eventId) : undefined;
  if (event?.image) return pictureSrc(`event/${event.id}`, event.image);
  const space = place.spaceId ? demo.spaces.find(({ id }) => id === place.spaceId) : undefined;
  return space?.image ? pictureSrc(`space/${space.id}`, space.image) : undefined;
}

/**
 * Where you met, as a picture: the event's or space's photo, else a coloured piece of map with an
 * icon. `map` shows the real map instead (only in the sheet: it asks the map server for tiles).
 */
export default function MetPicture({ place, disc = 32, map = false }: { place: MeetingPlace; disc?: number; map?: boolean }) {
  const photo = metPhoto(place);
  if (photo) return <img src={photo} alt="" decoding="async" />;
  if (map && typeof place.latitude === "number" && typeof place.longitude === "number")
    return <MapPreview latitude={place.latitude} longitude={place.longitude} zoom={15} passive description={t("people.metPicture", { place: place.name })} />;
  return <PlaceKindPicture kind={place.category} size={disc} seed={place.name} />;
}
