import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import { meetingWhen } from "#lib/meeting-date";
import Lucide from "./Lucide";
import "./MetCard.css";

interface Props {
  place: { name: string; date?: string };
  /** The place's photo or map; a pin on the map colour without one. */
  picture?: ReactNode;
  /** Opens the place to change it; without it the card only tells. */
  onEdit?: () => void;
}

/** "You met here in June 2025, Neighbourhood Garden": where and when you met, under the name. */
export default function MetCard({ place, picture, onEdit }: Props) {
  const when = meetingWhen(place.date);
  const body = <>
    <span className="met-card-picture">{picture ?? <Lucide name="map-pin" size={22} />}</span>
    <span className="met-card-text">
      <span className="met-card-when">{!when ? t("people.metHere") : when.relative ? t("people.metHereWhen", { when: when.text }) : t("people.metHereIn", { when: when.text })}</span>{" "}
      <span className="met-card-place">{place.name}</span>
    </span>
  </>;
  return onEdit
    ? <button type="button" className="met-card" onClick={onEdit} data-component="MetCard">
      {body}<span className="sr-only">{t("people.metHereChange")}</span><span className="met-card-edit"><Lucide name="pencil" size={18} /></span>
    </button>
    : <div className="met-card" data-component="MetCard">{body}</div>;
}
