/**
 * Demo filler: the generated sample population (`population.ts`) and the fixture people, posts,
 * events and spaces the live build shows so the early app feels alive and people can see how it
 * will look. Filler is never a real connection: the shared circle order (`circle-order.ts`) puts
 * it last ("Other people"), it never counts as a mutual connection, never gets a met or
 * close-friend treatment and never outranks real people.
 *
 * Live build (guests and signed-in accounts alike): every list shows the real data first and the
 * filler after it, in its own trailing groups (`fillerGroups`), each card marked "Dummy". Filler
 * is display-only and never reaches the server:
 * - post likes stay on this device (in memory, never sent);
 * - comments, share links, RSVPs, saves, reports, connect/follow and messages are off, with a
 *   small hint where the control would be (`FILLER_HINT`);
 * - it never enters the real stores (`demo.people/posts/events/spaces` in the live build), so
 *   counts, quotas, unread badges and attendee numbers stay real.
 *
 * The real build has `DEMO_FILLER = false`, so People, Posts, Events, Spaces and the profile
 * sections show only real data (the Apple app mirrors this in `DemoFiller.swift`). The fixture
 * build (no live backend) is for tests only and keeps its sample data.
 */
import { t } from "#lib/i18n";
import { REAL_BACKEND } from "./backend/mode";
import { events as fixtureEvents, people as fixturePeople, posts as fixturePosts, spaces as fixtureSpaces } from "./fixtures";
import type { ListGroup } from "./list-groups";
import { observable } from "./store";
import type { EventItem, Person, Post, SpaceItem } from "./types";

/**
 * Owner decision 18 Dec 2026 (real accounts): no dummy data in anything users see. Only the
 * fixture build (no live backend: unit, component and flow tests, local previews) has samples;
 * the real build (production, staging, guests, accounts) never mixes any in.
 */
export const DEMO_FILLER = !REAL_BACKEND;

/** Filler mixes in after real data: the live build only (the fixture demo is all samples). */
export const FILLER_MIXED = DEMO_FILLER && REAL_BACKEND;

/** The small note shown where an action on a filler item would be (read at render: UI language). */
export const FILLER_HINT = {
  get post() { return t("shell.fillerPost"); },
  get event() { return t("shell.fillerEvent"); },
  get space() { return t("shell.fillerSpace"); },
  get profile() { return t("shell.fillerProfile"); },
};

const POPULATION_ID = /^example-person-[1-9]\d*$/;

export function isDemoFiller(person: Pick<Person, "id" | "dummy"> | undefined | null): boolean {
  return !!person && (person.dummy === true || POPULATION_ID.test(person.id));
}

/** A filler post, event or space (marked when it was made filler below). */
export function isFillerItem(item: { dummy?: boolean } | undefined | null): boolean {
  return item?.dummy === true;
}

/** Mark people as filler (copies; the source fixtures stay untouched). Empty once filler is off. */
export function asDemoFiller(people: Person[]): Person[] {
  return DEMO_FILLER ? people.map((person) => ({ ...person, dummy: true })) : [];
}

function marked<T extends object>(items: T[]): (T & { dummy: true })[] {
  return DEMO_FILLER ? items.map((item) => ({ ...item, dummy: true as const })) : [];
}

/** The fixture people as filler (post authors, event hosts). */
export const fillerPeople: Person[] = asDemoFiller(fixturePeople);
/** Public fixture posts as filler. Observable so a local like re-renders. */
export const fillerPosts: Post[] = observable(marked(fixturePosts.filter((post) => post.audience === "public")));
export const fillerEvents: EventItem[] = observable(marked(fixtureEvents));
export const fillerSpaces: SpaceItem[] = observable(marked(fixtureSpaces));

/** A filler post by id (live build only). */
export function fillerPostById(id: string): Post | undefined {
  return FILLER_MIXED ? fillerPosts.find((post) => post.id === id) : undefined;
}

/** Real items, then the filler (live build only; the fixture demo returns `real`). */
export function withFiller<T>(real: T[], filler: T[]): T[] {
  return FILLER_MIXED ? [...real, ...filler] : real;
}

/** Filler list groups, after every real group: own keys, so headings never merge with real ones. */
export function fillerGroups<T>(groups: ListGroup<T>[]): ListGroup<T>[] {
  return groups.map((group) => ({ ...group, key: `filler:${group.key}` }));
}
