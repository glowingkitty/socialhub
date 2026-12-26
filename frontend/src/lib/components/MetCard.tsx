import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import { meetingWhen } from "#lib/meeting-date";
import type { MetOpening } from "#lib/met-opening";
import Lucide from "./Lucide";
import "./MetCard.css";

interface Props {
  place: { name: string; date?: string };
  /** The place's photo or map; a pin on the map colour without one. */
  picture?: ReactNode;
  /** What the card itself opens: the event or space page, else the place in Maps. */
  opening?: MetOpening;
  /** The pencil: change where you met. */
  onEdit?: () => void;
}

/**
 * "You met here in June 2025, Neighbourhood Garden": where and when you met, under the name. The
 * card opens the place and the pencil changes it: two controls side by side, never one in the other.
 */
export default function MetCard({ place, picture, opening, onEdit }: Props) {
  const when = meetingWhen(place.date);
  const body = <>
    <span className="met-card-picture">{picture ?? <Lucide name="map-pin" size={22} />}</span>
    <span className="met-card-text">
      <span className="met-card-when">{!when ? t("people.metHere") : when.relative ? t("people.metHereWhen", { when: when.text }) : t("people.metHereIn", { when: when.text })}</span>{" "}
      <span className="met-card-place">{place.name}</span>
    </span>
  </>;
  const told = opening ? <>{body}<span className="sr-only"> {opening.label}</span></> : body;
  return <div className="met-card" data-component="MetCard">
    {!opening ? <div className="met-card-main">{told}</div>
      : "href" in opening ? <a className="met-card-main" href={opening.href} target={opening.href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer">{told}</a>
      : <button type="button" className="met-card-main" onClick={opening.onOpen}>{told}</button>}
    {onEdit ? <button type="button" className="met-card-edit" aria-label={t("people.metHereChange")} title={t("people.metHereChange")} onClick={onEdit}><Lucide name="pencil" size={18} /></button> : null}
  </div>;
}
