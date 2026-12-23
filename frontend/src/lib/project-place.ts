/**
 * The place of a project (owner, 23 Dec 2026): a space picked by hand, a space named with "@" in
 * the description (suggested automatically, removable, and a removal sticks), or a place typed as
 * text. Apple counterpart: SocialHubKit ProjectPlace.swift. Privacy: the space is part of the
 * project body, sealed for met and close-friends projects (privacy-architecture.md PA-34).
 */
import type { MessageMention, Project, ProjectBody, ProjectMention } from "./types";

export interface ProjectPlace {
  space?: MessageMention;
  byHand: boolean;
  text: string;
  dismissed: string[];
}

export const emptyPlace: ProjectPlace = { byHand: false, text: "", dismissed: [] };

export function toMention(m: ProjectMention): MessageMention {
  return { kind: m.kind, id: m.id, name: m.name, ...(m.area ? { area: m.area } : {}), ...(m.starts_at ? { startsAt: m.starts_at } : {}) };
}

export function fromMention(m: MessageMention): ProjectMention {
  return { kind: m.kind, id: m.id, name: m.name, ...(m.area ? { area: m.area } : {}), ...(m.startsAt ? { starts_at: m.startsAt } : {}) };
}

/** An existing project: what was saved stays; spaces named but not saved as the place stay removed. */
export function placeFromBody(body?: ProjectBody): ProjectPlace {
  const place: ProjectPlace = { byHand: false, text: "", dismissed: [] };
  if (body?.space) {
    const named = body.mentions?.find((m) => m.kind === "space" && m.id === body.space!.id);
    place.space = named ? toMention(named) : { kind: "space", id: body.space.id, name: body.space.name ?? "" };
    place.byHand = true;
  } else if (body?.location) {
    place.text = body.location;
    place.byHand = true;
  }
  place.dismissed = (body?.mentions ?? []).filter((m) => m.kind === "space" && m.id !== place.space?.id).map((m) => m.id);
  return place;
}

/** The description changed: the first space named in it becomes the place unless chosen by hand or removed before. */
export function followMentions(place: ProjectPlace, mentions: MessageMention[]): ProjectPlace {
  if (place.byHand) return place;
  const space = mentions.find((m) => m.kind === "space" && !place.dismissed.includes(m.id));
  return space?.id === place.space?.id ? place : { ...place, space };
}

export function pickSpace(place: ProjectPlace, space: MessageMention): ProjectPlace {
  return { space, byHand: true, text: "", dismissed: place.dismissed.filter((id) => id !== space.id) };
}

export function pickText(place: ProjectPlace, value: string): ProjectPlace {
  const text = value.trim().slice(0, 300);
  return text ? { space: undefined, byHand: true, text, dismissed: place.dismissed } : removePlace(place);
}

/** The X on the card. A space taken from the description is not suggested again. */
export function removePlace(place: ProjectPlace): ProjectPlace {
  return { space: undefined, byHand: false, text: "", dismissed: place.space ? [...place.dismissed, place.space.id] : place.dismissed };
}

export function placeBody(place: ProjectPlace): Pick<ProjectBody, "space" | "location"> {
  return {
    ...(place.space ? { space: { id: place.space.id, ...(place.space.name ? { name: place.space.name } : {}) } } : {}),
    ...(place.text ? { location: place.text } : {}),
  };
}

/**
 * The space page's Projects section: the public projects listed for this space plus the projects
 * this device already opened (met, close friends) whose body links them here. Never asks the
 * server about non-public projects of a space (PA-34).
 */
export function projectsAtSpace(spaceId: string, listed: Project[], known: Project[]): Project[] {
  const seen = new Set<string>();
  return [...listed, ...known].filter((p) => {
    if (seen.has(p.id) || p.body?.space?.id !== spaceId) return false;
    seen.add(p.id);
    return true;
  });
}
