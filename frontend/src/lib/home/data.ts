/**
 * What this browser already holds, as the input of Home's shared logic (docs/specs/home.md). Nothing
 * here leaves the device: no request is made for Home, and nothing it shows is reported.
 */
import { REAL_BACKEND } from "../backend/mode";
import { isBlocked } from "../blocks";
import { canViewPost } from "../circles";
import { checkinState, timedEvents } from "../checkin-state";
import { relationOf } from "../circle-order";
import { demo } from "../demo";
import { isDemoFiller } from "../demo-filler";
import { goingPeople } from "../event-people";
import { interestKeysOf, ownInterests } from "../interests";
import { distanceKm } from "../list-groups";
import { nextOpening, parseOpeningHours } from "../opening-hours";
import { locatedMe, shownPoint } from "../own-location";
import { homeOf, metPlaceOf, nearby, whereaboutsOf } from "../people-order";
import { knownCity } from "../places";
import { postCreatedAt } from "../post-time";
import { linkedProfileId } from "../private-messengers";
import { directoryPeople } from "../public-directory";
import { isUnanswered } from "../reply-reminders";
import { shownAround } from "../shown-around";
import type { Conversation, EventItem, GeoPoint, Person, SpaceItem } from "../types";
import type { History } from "./core";
import { homePicks, topicChoices, pickedInterests } from "./picks";

const HOUR = 3_600_000;
const ms = (value: string | null | undefined) => {
  const at = value ? Date.parse(value) : NaN;
  return Number.isNaN(at) ? undefined : at;
};
export const utcOffset = (now: number) => -new Date(now).getTimezoneOffset();
/** The live build keeps the sample people, events and spaces beside the real ones: never on Home. */
const real = (person: Person) => !isDemoFiller(person) && (!REAL_BACKEND || person.id.startsWith("acct:"));
const sample = (item: EventItem | SpaceItem) => !!item.dummy || (REAL_BACKEND && !item.live && !item.listingSource && !item.own && !("body" in item && item.body));
export const homeCityName = () => shownAround().city;

/** When someone's shared city last changed, as this device saw it: presence itself carries no time. */
export type SeenPlaces = Record<string, { city: string; since?: number }>;

/** Every UTC offset (minutes) a city can have: solar time, an hour earlier, up to two later. Unknown: none. */
export function possibleOffsets(city: string | undefined, here: string, now: number): number[] {
  if (nearby(city, here)) return [utcOffset(now)];
  const point = knownCity(city);
  if (!point) return [];
  const solar = Math.round(point.longitude / 15) * 60;
  return [-60, 0, 60, 120].map((step) => solar + step);
}

/** The other person of a 1:1 chat. */
export const partnerOf = (chat: Conversation) => (chat.group || chat.personIds.length !== 1 ? undefined : chat.personIds[0]);
export function lastMessageAt(chat: Conversation): number | undefined {
  for (let index = chat.messages.length - 1; index >= 0; index--) {
    const message = chat.messages[index];
    if (!message.system && !message.deleted) return ms(message.sentAt) ?? ms(chat.lastActivityAt);
  }
  return ms(chat.lastActivityAt);
}
export const wroteLast = (chat: Conversation) => chat.messages.filter((message) => !message.system).at(-1)?.authorId;
const muted = (chat: Conversation, now: number) => !!chat.mutedUntil && (chat.mutedUntil === "always" || (ms(chat.mutedUntil) ?? 0) > now);

const pointOf = (item: EventItem | SpaceItem): GeoPoint | undefined => {
  const area = "area" in item ? item.area : undefined;
  const latitude = item.latitude ?? area?.latitude, longitude = item.longitude ?? area?.longitude;
  return latitude === undefined || longitude === undefined ? undefined : { latitude, longitude };
};
export const startOf = (event: EventItem) => ms(timedEvents([event])[0].startsAt);
export const endOf = (event: EventItem) => ms(timedEvents([event])[0].endsAt) ?? (startOf(event) ?? 0) + 3 * HOUR;
export const opensNow = (space: SpaceItem, now: number) => {
  const week = parseOpeningHours(space.hours);
  return !!week && !!nextOpening(week, new Date(now))?.open;
};

function eventsInput(centre: GeoPoint | undefined, picked: Set<string>) {
  return demo.events.flatMap((event) => {
    const start = startOf(event);
    if (start === undefined || event.parentEventId) return [];
    const point = pointOf(event);
    const declined = event.rsvp?.approval === "declined";
    const going = !!event.going && !declined && event.rsvp?.approval !== "pending";
    const interests = event.interests ?? [];
    return [{
      id: event.id, start_ms: start, end_ms: endOf(event), going, interests,
      people: goingPeople(event).filter((id) => id !== "me" && !isBlocked(id)),
      distance_km: point && centre ? distanceKm(centre, point) : undefined,
      excluded: !!event.cancelled || sample(event) || declined || isBlocked(event.hostId) || (!!event.own && !going)
        || (!going && picked.size > 0 && !interests.some((id) => picked.has(id))),
    }];
  });
}
function spacesInput(centre: GeoPoint | undefined, picked: Set<string>, now: number) {
  return demo.spaces.map((space) => {
    const point = pointOf(space);
    const interests = space.interests ?? [];
    return {
      id: space.id, interests, open_now: opensNow(space, now),
      distance_km: point && centre ? distanceKm(centre, point) : undefined,
      excluded: sample(space) || isBlocked(space.hostId) || (picked.size > 0 && !interests.some((id) => picked.has(id))),
    };
  });
}

/** Updates what this device knows of where people are; the first time it sees someone says nothing. */
export function notePlaces(known: SeenPlaces, now: number): SeenPlaces {
  const next: SeenPlaces = {};
  for (const person of demo.people) {
    if (!person.connected || !person.currentCity) continue;
    const before = known[person.id];
    next[person.id] = !before ? { city: person.currentCity } : before.city === person.currentCity ? before : { city: person.currentCity, since: now };
  }
  return next;
}

export function planInput(now: number, history: History | undefined, seen: Set<string>, places: SeenPlaces) {
  const me = locatedMe(demo.me);
  const where = whereaboutsOf(me, homeCityName());
  const centre = shownPoint() ?? knownCity(where.here);
  const picked = pickedInterests();
  const chats = demo.conversations;
  const birthdays = new Map(demo.contacts.flatMap((contact) => {
    const id = linkedProfileId(contact);
    return id && contact.birthday ? [[id, { m: contact.birthday.m, d: contact.birthday.d }] as const] : [];
  }));
  const talks = new Map<string, Conversation>();
  for (const chat of chats) {
    const person = partnerOf(chat);
    if (person && !talks.has(person)) talks.set(person, chat);
  }
  const people = demo.people.filter(real).map((person) => {
    const chat = talks.get(person.id);
    const met = relationOf(person);
    const home = homeOf(person);
    const since = places[person.id]?.since;
    const place = met === "other" ? "elsewhere" : metPlaceOf(person, where);
    return {
      id: person.id, relation: met,
      place: place === "inTown" ? "in_town" : place,
      arrived_ms: place === "inTown" ? since : undefined,
      returned_ms: place === "local" ? since : undefined,
      met_ms: ms(person.meetingPlace?.date), met_event: person.meetingPlace?.eventId,
      last_talk_ms: chat && lastMessageAt(chat),
      needs_reply: !!chat && isUnanswered(chat),
      birthday: birthdays.get(person.id),
      interests: interestKeysOf(person, met !== "other"),
      utc_offsets: possibleOffsets(person.currentCity ?? home, where.here, now),
      excluded: isBlocked(person.id) || (!!chat && (!!chat.archived || muted(chat, now))),
    };
  });
  const shown = new Set(history?.current ?? []);
  return {
    now_ms: now, utc_offset: utcOffset(now), interests: ownInterests(demo.me).map((own) => own.key), people,
    chats: chats.map((chat) => ({
      id: chat.id, person: partnerOf(chat), last_ms: lastMessageAt(chat) ?? 0, needs_reply: isUnanswered(chat),
      excluded: !lastMessageAt(chat) || !!chat.archived || !!chat.request || muted(chat, now) || chat.personIds.some((id) => !chat.group && isBlocked(id)),
    })),
    events: eventsInput(centre, picked),
    posts: demo.posts.flatMap((post) => {
      const author = demo.people.find((person) => person.id === post.authorId && real(person));
      const at = postCreatedAt(post);
      // A post that is on Home now stays until the next part of the day, seen or not.
      return !author || at === undefined ? [] : [{ id: post.id, author: author.id, at_ms: at, seen: seen.has(post.id) && !shown.has(`post:${post.id}`),
        excluded: !!post.dummy || isBlocked(author.id) || !canViewPost(post, author, demo.me.id) }];
    }),
    spaces: spacesInput(centre, picked, now),
    checkin: checkinState.event ? { event: checkinState.event.eventId, ends_ms: ms(checkinState.event.endsAt) ?? now,
      here: checkinState.here?.eventId === checkinState.event.eventId ? checkinState.here.people.map((person) => person.id) : [] } : undefined,
    checkins_off: !checkinState.loaded || !checkinState.settings.enabled,
    history,
  };
}

/** People with a public profile, as on People; no one else is ever shown to a visitor. */
export const publicPeople = (): Person[] => {
  const listed = directoryPeople(new Set());
  return listed.length ? listed : demo.people.filter((person) => person.publicDirectory && !person.connected && !isBlocked(person.id));
};
export function visitorInput(now: number) {
  const centre = shownPoint() ?? knownCity(homeCityName());
  return {
    now_ms: now, picks: homePicks.list, topics: topicChoices(),
    people: publicPeople().map((person) => ({ id: person.id, interests: interestKeysOf(person, false) })),
    events: eventsInput(centre, new Set()), spaces: spacesInput(centre, new Set(), now),
  };
}
