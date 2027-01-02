/** Home's words (docs/specs/home.md): the logic names reasons, this turns them into sentences. */
import type { Pick } from "./picks";
import { demo } from "../demo";
import { interestLabel, interestKeysOf } from "../interests";
import { formatDate, formatList, formatRelative } from "../i18n/format";
import { t, type PlainMessageKey as PlainKey } from "../i18n";
import { eventTimeText } from "../gatherings";
import { privateNameOf } from "../display-name";
import { homeOf } from "../people-order";
import type { Conversation, EventItem, Person, SpaceItem } from "../types";
import type { LucideName } from "../design/generated/lucide";
import type { PictureType } from "../type-pictures";
import { nextOpening, parseOpeningHours } from "../opening-hours";
import { spaceTypeLabel } from "../space-types";
import type { Card, Greeting, PlanSection } from "./core";
import { homeCityName, lastMessageAt, startOf, wroteLast } from "./data";

const DAY = 86_400_000;

/** 1 January 2024 was a Monday. */
const weekday = (day: number) => formatDate(new Date(2024, 0, 1 + day), { weekday: "long" });
export const firstName = (person: Person) => privateNameOf(person).trim().split(/\s+/)[0] ?? "";
export const eventById = (id: string) => demo.events.find((event) => event.id === id);

const daysAgo = (at: number, now: number) => {
  const midnight = (value: number) => { const date = new Date(value); return new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime(); };
  return Math.round((midnight(now) - midnight(at)) / DAY);
};
/** "2 hours ago", "yesterday", "5 weeks ago". */
export const ago = (at: number, now: number) =>
  formatRelative(daysAgo(at, now) === 1 ? now - DAY : at, now, { numeric: "auto", style: "long" });

export function greeting(value: Greeting): { kicker: string; title: string } {
  const city = homeCityName();
  const me = demo.me.name.trim().split(/\s+/)[0] ?? "";
  const event = "event" in value ? eventById(value.event)?.title ?? "" : "";
  switch (value.kind) {
    case "good_morning": return { kicker: t("home.goodMorning"), title: me };
    case "good_to_see_you": return { kicker: t("home.goodToSeeYou"), title: me };
    case "part_of_day": return { kicker: t(value.slot === "evening" ? "home.eveningIn" : "home.afternoonIn", { day: weekday(value.weekday) }), title: city };
    case "day": return { kicker: t("home.dayIn", { day: weekday(value.weekday) }), title: city };
    case "at_event": return { kicker: t("home.youreAt"), title: event };
    case "met_yesterday": return { kicker: t("home.yesterdayAt", { event }), title: t("home.youMet", { count: value.count }) };
  }
}

export function sectionTitle({ kind, when, cards }: PlanSection, firstDay: boolean, now: number): { icon: LucideName; title: string } {
  const by = (today: PlainKey, tonight: PlainKey, tomorrow: PlainKey) => when === "today" ? t(today) : when === "tonight" ? t(tonight) : when === "tomorrow" ? t(tomorrow) : null;
  switch (kind) {
    case "going": {
      const at = startOf(eventById(cards[0].id)!) ?? now;
      return { icon: "calendar", title: by("home.goingToday", "home.goingTonight", "home.goingTomorrow")
        ?? t("home.goingOn", { day: -daysAgo(at, now) < 7 ? formatDate(at, { weekday: "long" }) : formatDate(at, { day: "numeric", month: "long" }) }) };
    }
    case "on_now": return { icon: "map-pin", title: t("home.onNow") };
    case "also_going": return { icon: "users", title: by("home.alsoGoingToday", "home.alsoGoingTonight", "home.alsoGoingTomorrow") ?? t("home.alsoGoing") };
    case "here_now": return { icon: "users", title: t("home.hereNow") };
    case "my_code": return { icon: "qr-code", title: t(firstDay ? "home.startHere" : "home.metSomeone") };
    case "after_this": return { icon: "clock", title: t("home.afterThis") };
    case "chats": return { icon: "message-circle", title: t("home.recentChats") };
    case "in_town": return { icon: "plane-landing", title: when === "today" ? t("home.inTownToday") : when === "yesterday" ? t("home.inTownYesterday") : t("home.inTown") };
    case "catch_up": return { icon: "phone", title: t("home.catchUp") };
    case "week": return { icon: "calendar", title: t("home.thisWeek") };
    case "tomorrow": return { icon: "calendar", title: t("home.tomorrow") };
    case "friends": return { icon: "users", title: t("home.fromFriends") };
    case "close_friends": return { icon: "users", title: t("home.fromCloseFriends") };
    case "say_more": return { icon: "hand", title: t("home.sayMore") };
    case "stay_in_touch": return { icon: "sparkles", title: t("home.stayInTouch") };
    case "see_again": return { icon: "calendar", title: t("home.seeAgain") };
    case "bring_people": return { icon: "book-user", title: t("home.bringPeople") };
  }
}

/** The line under someone's name, by why they are here. */
export function personLine(kind: PlanSection["kind"], card: Card, person: Person, now: number): string {
  const chat = demo.conversations.find((c) => !c.group && c.personIds.length === 1 && c.personIds[0] === person.id);
  const event = card.event ? eventById(card.event) : undefined;
  const met = () => person.meetingPlace?.name ? t("home.metAt", { place: event?.title ?? person.meetingPlace.name }) : undefined;
  const likes = () => {
    const keys = interestKeysOf(person, !!person.connected).slice(0, 2);
    return keys.length ? t("home.likes", { interests: formatList(keys.map(interestLabel)) }) : undefined;
  };
  if (card.birthday) return t("home.birthdayToday");
  switch (kind) {
    case "also_going": {
      const at = event && startOf(event);
      return event ? (at && at > now ? `${event.title}, ${eventTimeText(at)}` : event.title) : "";
    }
    case "here_now": return event ? t("home.hereNowNote", { event: event.title }) : "";
    case "in_town": {
      const home = homeOf(person) ?? "";
      return !home ? "" : t(home === homeCityName() ? "home.backIn" : "home.fromCity", { city: home });
    }
    case "say_more": return met() ?? likes() ?? "";
    case "stay_in_touch": return likes() ?? met() ?? "";
    default: {
      if (card.chat_button === "reply") return t("home.waitingForYou");
      const last = chat && lastMessageAt(chat);
      return last ? t("home.lastTalked", { when: ago(last, now) }) : met() ?? likes() ?? "";
    }
  }
}

/** Who wrote and when; never what. */
export function chatLine(chat: Conversation, now: number): string {
  const at = lastMessageAt(chat) ?? now;
  const mine = wroteLast(chat) === "me" || wroteLast(chat) === demo.me.id;
  const days = daysAgo(at, now);
  if (days < 2) return t(mine ? "home.youWrote" : "home.wrote", { when: ago(at, now) });
  const day = days < 7 ? formatDate(at, { weekday: "long" }) : formatDate(at, { day: "numeric", month: "short" });
  return t(mine ? "home.youWroteOn" : "home.wroteOn", { day });
}
export const eventDay = (event: EventItem) => formatDate(startOf(event) ?? 0, { day: "numeric", month: "short" });
export const eventLine = (event: EventItem, day: boolean) =>
  [day ? eventDay(event) : "", eventTimeText(startOf(event) ?? 0), event.venue].filter(Boolean).join(" · ");

export function spaceLine(space: SpaceItem, now: number): string {
  const week = parseOpeningHours(space.hours);
  const next = week && nextOpening(week, new Date(now));
  if (!next?.open) return spaceTypeLabel(space.category);
  const end = new Date(now);
  end.setHours(0, next.hours.end, 0, 0);
  return t("home.openUntil", { time: eventTimeText(end.getTime()) });
}
export const names = (ids: string[]) => ids.flatMap((id) => demo.people.find((person) => person.id === id) ?? []).map(firstName);

const TILE_KEYS: Record<PictureType, PlainKey> = {
  games: "home.tileGames", crafts: "home.tileCrafts", outdoors: "home.tileOutdoors", music: "home.tileMusic",
  food: "home.tileFood", tech: "home.tileTech", learning: "home.tileLearning", community: "home.tileCommunity",
};
export const tileLabel = (type: PictureType) => t(TILE_KEYS[type]);
/** What was chosen, as words: the finer topics, or the picture's name. */
export const pickNames = (picks: Pick[]) => picks.flatMap(({ category, topics }) => topics?.length ? topics.map(interestLabel) : [tileLabel(category)]);
