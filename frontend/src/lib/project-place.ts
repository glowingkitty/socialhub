/**
 * The place of a project (owner, 23 Dec 2026): a space or an event (a hackathon) picked by hand,
 * one named with "@" in the description (suggested automatically, an event before a space,
 * removable, and a removal sticks), or a place typed as text. Apple counterpart: SocialHubKit
 * ProjectPlace.swift. Privacy: the link is part of the project body, sealed for met and
 * close-friends projects; a private event's name stays out of it (privacy-architecture.md PA-34).
 */
import type { MessageMention, Project, ProjectBody, ProjectMention } from "./types";

export interface ProjectPlace {
  linked?: MessageMention;
  byHand: boolean;
  text: string;
  /** `kind:id` of spaces and events the person removed. */
  dismissed: string[];
}

export const emptyPlace: ProjectPlace = { byHand: false, text: "", dismissed: [] };

const key = (m: { kind: string; id: string }) => `${m.kind}:${m.id}`;
const isPlace = (m: MessageMention) => m.kind === "space" || m.kind === "event";

export function toMention(m: ProjectMention): MessageMention {
  return { kind: m.kind, id: m.id, name: m.name, ...(m.area ? { area: m.area } : {}), ...(m.starts_at ? { startsAt: m.starts_at } : {}) };
}

export function fromMention(m: MessageMention): ProjectMention {
  return { kind: m.kind, id: m.id, name: m.name, ...(m.area ? { area: m.area } : {}), ...(m.startsAt ? { starts_at: m.startsAt } : {}) };
}

/** An existing project: what was saved stays; places named but not saved as the place stay removed. */
export function placeFromBody(body?: ProjectBody): ProjectPlace {
  const place: ProjectPlace = { byHand: false, text: "", dismissed: [] };
  const saved = body?.event ?? body?.space;
  if (saved) {
    const kind = body?.event ? "event" : "space";
    const named = body?.mentions?.find((m) => m.kind === kind && m.id === saved.id);
    place.linked = named ? toMention(named) : { kind, id: saved.id, name: saved.name ?? "" };
    place.byHand = true;
  } else if (body?.location) {
    place.text = body.location;
    place.byHand = true;
  }
  place.dismissed = (body?.mentions ?? []).map(toMention).filter((m) => isPlace(m) && key(m) !== (place.linked && key(place.linked))).map(key);
  return place;
}

/** The description changed: the first event named in it, else the first space, unless chosen by hand or removed before. */
export function followMentions(place: ProjectPlace, mentions: MessageMention[]): ProjectPlace {
  if (place.byHand) return place;
  const open = mentions.filter((m) => isPlace(m) && !place.dismissed.includes(key(m)));
  const linked = open.find((m) => m.kind === "event") ?? open.find((m) => m.kind === "space");
  return linked && place.linked && key(linked) === key(place.linked) ? place : { ...place, linked };
}

export function pickPlace(place: ProjectPlace, linked: MessageMention): ProjectPlace {
  if (!isPlace(linked)) return place;
  return { linked, byHand: true, text: "", dismissed: place.dismissed.filter((k) => k !== key(linked)) };
}

export function pickText(place: ProjectPlace, value: string): ProjectPlace {
  const text = value.trim().slice(0, 300);
  return text ? { linked: undefined, byHand: true, text, dismissed: place.dismissed } : removePlace(place);
}

/** The X on the card. A space or event taken from the description is not suggested again. */
export function removePlace(place: ProjectPlace): ProjectPlace {
  return { linked: undefined, byHand: false, text: "", dismissed: place.linked ? [...place.dismissed, key(place.linked)] : place.dismissed };
}

/** The body fields. A non-public event's name stays out (PA-34). */
export function placeBody(place: ProjectPlace, privateEvent = false): Pick<ProjectBody, "space" | "event" | "location"> {
  const linked = place.linked;
  const named = linked?.name && !(privateEvent && linked.kind === "event");
  const ref = linked ? { id: linked.id, ...(named ? { name: linked.name } : {}) } : undefined;
  return {
    ...(linked?.kind === "space" ? { space: ref } : {}),
    ...(linked?.kind === "event" ? { event: ref } : {}),
    ...(place.text ? { location: place.text } : {}),
  };
}

/**
 * The project page's place card. An event this device can open is shown as it knows it; a private
 * event it can't open (no name in the body) is not shown at all.
 */
export function linkedPlace(project: Project, resolve: (eventId: string) => MessageMention | undefined = () => undefined): MessageMention | undefined {
  const linked = placeFromBody(project.body).linked;
  if (!linked) return undefined;
  if (linked.kind === "event") return resolve(linked.id) ?? (project.body?.event?.name ? linked : undefined);
  return linked;
}

/**
 * A space or event page's Projects section: the public projects listed for it plus the projects
 * this device already opened (met, close friends) whose body links them there. Never asks the
 * server about non-public projects of a place (PA-34).
 */
export function projectsAt(kind: "space" | "event", id: string, listed: Project[], known: Project[]): Project[] {
  const seen = new Set<string>();
  return [...listed, ...known].filter((p) => {
    const ref = kind === "event" ? p.body?.event : p.body?.space;
    if (seen.has(p.id) || ref?.id !== id) return false;
    seen.add(p.id);
    return true;
  });
}

export const projectsAtSpace = (spaceId: string, listed: Project[], known: Project[]) => projectsAt("space", spaceId, listed, known);
