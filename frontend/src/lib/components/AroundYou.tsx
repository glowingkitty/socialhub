import { useId, type ReactNode } from "react";
import type { EventItem, GeoPoint, Person, SpaceItem } from "#lib/types";
import { NEARBY_KM, placementOf } from "#lib/circle-order";
import { distanceKm } from "#lib/list-groups";
import { gatheringPoint } from "#lib/gathering-geo";
import { knownCity } from "#lib/places";
import { sectionHref } from "#lib/navigation";
import ProfileCard from "./ProfileCard";
import GatheringCard from "./GatheringCard";
import "./AroundYou.css";
import { t, useLanguage } from "#lib/i18n";

export interface AroundYouPicks {
  people: Person[];
  events: EventItem[];
  spaces: SpaceItem[];
}

interface Props extends AroundYouPicks {
  dummy?: boolean;
  onPerson: (id: string) => void;
  onEvent: (id: string) => void;
  onSpace: (id: string) => void;
}

/**
 * The break after every 10 posts (no infinite scroll): a few people, events and spaces near
 * the user with links into their sections. A sub-row without items is left out.
 */
export default function AroundYou({ people, events, spaces, dummy, onPerson, onEvent, onSpace }: Props) {
  useLanguage();
  const id = useId();
  if (!people.length && !events.length && !spaces.length) return null;
  const row = (key: string, title: string, section: "people" | "events" | "spaces", label: string, cards: ReactNode) => (
    <div className="around-row" data-around={key} data-component="AroundYou">
      <div className="around-row-heading" data-component="AroundYou">
        <h3 id={`${id}-${key}`} data-component="AroundYou">{title}</h3>
        <a className="button outline around-link" href={sectionHref(section, { preservePanel: false })} data-component="AroundYou">{label}</a>
      </div>
      <div className={`around-cards ${key}`} role="list" aria-labelledby={`${id}-${key}`} data-component="AroundYou">{cards}</div>
    </div>
  );
  return (
    <section className="around-you" aria-labelledby={id} data-around-you data-component="AroundYou">
      <h2 id={id} className="around-title" data-component="AroundYou">{t("places.aroundYou")}</h2>
      {people.length ? row("people", t("places.peopleNearby"), "people", t("places.seePeople"), people.map((person) => (
        <div role="listitem" key={person.id} className="around-card person"><ProfileCard person={person} dummy={dummy || person.dummy} mode="background" onOpen={() => onPerson(person.id)} /></div>
      ))) : null}
      {events.length ? row("events", t("events.nearby"), "events", t("places.seeEvents"), events.map((event) => (
        <div role="listitem" key={event.id} className="around-card gathering-item"><GatheringCard kind="event" item={event} compact dummy={dummy || event.dummy} onOpen={() => onEvent(event.id)} /></div>
      ))) : null}
      {spaces.length ? row("spaces", t("spaces.nearby"), "spaces", t("places.seeSpaces"), spaces.map((space) => (
        <div role="listitem" key={space.id} className="around-card gathering-item"><GatheringCard kind="space" item={space} compact dummy={dummy || space.dummy} onOpen={() => onSpace(space.id)} /></div>
      ))) : null}
    </section>
  );
}

function rotate<T>(items: T[], block: number, count: number): T[] {
  if (items.length <= count) return items;
  const start = (block * count) % items.length;
  return [...items.slice(start), ...items.slice(0, start)].slice(0, count);
}

/** Nearby picks for the break after block `block` (each break shows the next few). */
export function aroundYouPicks(
  { me, people, events, spaces, city, point }: { me: Person; people: Person[]; events: EventItem[]; spaces: SpaceItem[]; city: string; point?: GeoPoint },
  block: number,
): AroundYouPicks {
  const centre = knownCity(city) ?? point;
  const near = (item: EventItem | SpaceItem) => {
    if (!centre) return true;
    return distanceKm(gatheringPoint(item), centre) <= NEARBY_KM;
  };
  const nearbyPeople = people
    .filter((person) => person.id !== me.id && placementOf(person, city, point).nearby)
    .sort((a, b) => placementOf(a, city, point).circle - placementOf(b, city, point).circle || a.id.localeCompare(b.id));
  return {
    people: rotate(nearbyPeople, block, 4),
    events: rotate(events.filter(near), block, 2),
    spaces: rotate(spaces.filter(near), block, 2),
  };
}
