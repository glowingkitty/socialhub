import type { MouseEvent } from "react";
import type { MeetingPlace } from "#lib/types";
import type { MapDestination } from "#lib/maps-directions";
import MetPicture from "./MetPicture";
import NavigateAction from "./NavigateAction";
import "./ChatPlaceLook.css";

const keep = (event: MouseEvent) => event.stopPropagation();

/**
 * A place, space or event in a chat (refined design): its picture, the name with one line about it
 * and Navigate. A tap opens the page of a space or event. No map picture: that would ask the map
 * server for tiles as soon as the message shows.
 */
export default function ChatPlaceLook({ place, detail, destination, openLabel, onOpen }: {
  place: MeetingPlace; detail?: string;
  /** Without one (the reader doesn't know the address) there is no Navigate. */
  destination?: MapDestination;
  openLabel?: string; onOpen?: () => void;
}) {
  const inside = <>
    <span className="chat-place-look-picture"><MetPicture place={place} disc={56} /></span>
    <span className="chat-place-look-text"><strong dir="auto">{place.name}</strong>{detail && <span dir="auto">{detail}</span>}</span>
  </>;
  return <div className="chat-place-look" data-component="ChatPlaceLook" data-navigate={destination ? "" : undefined}>
    {onOpen ? <button type="button" className="chat-place-look-open" aria-label={openLabel} onClick={(event) => { event.stopPropagation(); onOpen(); }}>{inside}</button>
      : <div className="chat-place-look-open">{inside}</div>}
    {destination && <span className="chat-place-look-navigate" onClick={keep}><NavigateAction place={destination} round={44} /></span>}
  </div>;
}
