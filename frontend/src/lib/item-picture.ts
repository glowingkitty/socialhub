/**
 * The refined design's picture for an event or space (docs/ui/refined): its own, then the place's,
 * then a real map of the spot, then the drawing for its type. Pictures that fail to load are skipped.
 */
import { useState } from "react";
import { API_URL } from "./backend/mode";
import { demo } from "./demo";
import { postMedia } from "./demo-post-store";
import { catalogPhotosOff, videoOff } from "./media";
import { usePictureTint } from "./picture-tint";
import { pictureType, typePictureColour, type PictureType } from "./type-pictures";
import type { EventItem, Post, SpaceItem, SpacePhoto } from "./types";
import { spacePhotoUrl } from "./components/SpacePhotos";

export interface ItemPicture {
  src?: string;
  type: PictureType;
  /** It is the item's own cover: an AI mark belongs on it. */
  own: boolean;
  /** Attribution to show on the picture. */
  credit?: string;
  map: boolean;
  onError: () => void;
}

const isEvent = (item: EventItem | SpaceItem): item is EventItem => "attendees" in item;
/** A picture's address, unless demo media is switched off (then its type's drawing stands in). */
const usable = (item: EventItem | SpaceItem) => (item.image && (item.live || !videoOff(item.image)) ? item.image : undefined);

export function useItemPicture(item: EventItem | SpaceItem, size: "thumbnail" | "feed" = "thumbnail"): ItemPicture {
  const [failed, setFailed] = useState<string[]>([]);
  const event = isEvent(item);
  const cover = (event && item.cover ? postMedia({ id: item.id } as Post)[0]?.[size] : undefined) || usable(item);
  const place = event && !item.addressHidden && item.spaceId ? demo.spaces.find((space) => space.id === item.spaceId) : undefined;
  const photo = catalogPhotosOff ? undefined : item.photos?.[0] ?? place?.photos?.[0];
  const map = item.live && (!event || item.audience === "public") && item.latitude !== undefined && item.longitude !== undefined
    ? `${API_URL}/public/map-images/${event ? "event" : "space"}/${encodeURIComponent(item.id)}` : undefined;
  const options: { src?: string; own?: boolean; credit?: string; map?: boolean }[] = [
    { src: cover, own: true },
    { src: photo && spacePhotoUrl(photo), credit: photo?.attribution },
    { src: place && usable(place) },
    { src: map, map: true, credit: "© OpenStreetMap" }, // i18n-ignore: map attribution
  ];
  const found = options.find(({ src }) => src && !failed.includes(src));
  return {
    src: found?.src, type: pictureType(item), own: !!found?.own, credit: found?.credit, map: !!found?.map,
    onError: () => { if (found?.src) setFailed((list) => [...list, found.src!]); },
  };
}

/** The colour behind an opened item. */
export const useItemTint = (picture: Pick<ItemPicture, "src" | "type">) => usePictureTint(picture.src, typePictureColour(picture.type))!;

/** Every photo of the place that may be shown here. */
export const placePhotos = (item: EventItem | SpaceItem): SpacePhoto[] => catalogPhotosOff ? [] : item.photos ?? [];
