/**
 * Home (docs/specs/home.md): who and what matters in this part of the day, picked on this device from
 * what it already holds. It ends after "What would you like more of?"; there is no endless feed.
 */
import { useEffect, useLayoutEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { backend } from "#lib/backend";
import { errorCode, friendlyError } from "#lib/backend/errors";
import { useGuestAccount } from "#lib/backend/guest";
import { REAL_BACKEND } from "#lib/backend/mode";
import { checkinState, checkInEvent, loadCheckins } from "#lib/checkin-state";
import { demo, notify, ui } from "#lib/demo";
import { bringPeople, openSection, showCode } from "#lib/home/actions";
import type { PlanSection } from "#lib/home/core";
import { homeCityName, lastMessageAt, opensNow, publicPeople } from "#lib/home/data";
import { homePicks } from "#lib/home/picks";
import { calmIn, homeState, refreshHome, stirred } from "#lib/home/state";
import { chatLine, eventById, eventDay, eventLine, firstName, greeting, personLine, sectionTitle, spaceLine } from "#lib/home/texts";
import { t, useLanguage } from "#lib/i18n";
import { formatList } from "#lib/i18n/format";
import { shownPoint } from "#lib/own-location";
import { openPanel } from "#lib/panels";
import { knownCity } from "#lib/places";
import { loadDirectory, nearOf, publicDirectoryFetch } from "#lib/public-directory";
import { isUnanswered } from "#lib/reply-reminders";
import { matchesSearch } from "#lib/search-text";
import { useStore } from "#lib/store";
import { pictureType } from "#lib/type-pictures";
import type { EventItem, Person, Section, SpaceItem } from "#lib/types";
import { hasGuestData, isVisitor } from "#lib/visitor";
import { ActionCard, ChatsCard, EventCard, Face, ItemPictureView, ItemRow, MoreRow, PeopleArt, PersonCard, PersonTile, PostCard, PostPicture } from "#lib/components/HomeCards";
import HomeFilterSheet from "#lib/components/HomeFilterSheet";
import { HomeSection } from "#lib/components/HomeSection";
import HomeStart from "#lib/components/HomeStart";
import TypePicture from "#lib/components/TypePicture";
import "./HomePage.css";

const MINUTE = 60_000;
/** One column on a phone and in the narrow list beside an open item, two on an iPad upright, three on a laptop. */
const columnsFor = (width: number) => (width >= 1080 ? 3 : width >= 660 ? 2 : 1);

/** Keeps the plan current: changes show at once, but never while someone scrolls or is about to tap. */
function useHome(visitor: boolean) {
  const revision = useStore();
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const [tick, setTick] = useState(0);
  useEffect(() => {
    const again = () => setTick((n) => n + 1);
    const visible = () => { if (document.visibilityState === "visible") again(); };
    const events = ["pointerdown", "pointermove", "touchmove", "wheel", "keydown"] as const;
    for (const name of events) window.addEventListener(name, stirred, { passive: true });
    window.addEventListener("scroll", stirred, { passive: true });
    document.addEventListener("visibilitychange", visible);
    const every = setInterval(again, MINUTE);
    return () => {
      for (const name of events) window.removeEventListener(name, stirred);
      window.removeEventListener("scroll", stirred);
      document.removeEventListener("visibilitychange", visible);
      clearInterval(every);
    };
  }, []);
  const picks = homePicks.list;
  const applied = useRef(picks);
  useEffect(() => {
    // The first view and someone's own filter change don't wait.
    const first = visitor ? !homeState.visitor : !homeState.plan;
    const own = applied.current !== picks;
    const run = () => {
      const wait = first || own ? 0 : calmIn();
      if (wait) timer.current = setTimeout(run, wait);
      else { applied.current = picks; void refreshHome(visitor); }
    };
    clearTimeout(timer.current);
    timer.current = setTimeout(run, first || own ? 0 : 200);
    return () => clearTimeout(timer.current);
  }, [revision, tick, visitor, picks]);
}

const person = (id: string) => demo.people.find((one) => one.id === id);
const some = <T,>(items: (T | undefined)[]) => items.filter((item): item is T => item !== undefined);

function PlanPart({ section, columns, now, firstDay, guest }: { section: PlanSection; columns: number; now: number; firstDay: boolean; guest: boolean }): ReactNode {
  const { kind, cards } = section;
  const wide = columns > 1;
  const alone: PlanSection["kind"][] = ["my_code", "bring_people", "chats"];
  const shown = alone.includes(kind) ? cards : cards.filter(({ id }) => (kind.endsWith("friends") ? demo.posts.some((post) => post.id === id) : person(id) || eventById(id)));
  if (!shown.length && kind !== "my_code" && kind !== "bring_people") return null;
  const { icon, title } = sectionTitle({ ...section, cards: shown }, firstDay, now);
  const part = (span: number, children: ReactNode, options: { rows?: boolean; pair?: boolean } = {}) =>
    <HomeSection icon={icon} title={title} span={span} columns={columns} {...options}>{children}</HomeSection>;
  switch (kind) {
    case "going": case "after_this":
      return part(1, shown.slice(0, 1).map((card) => <EventCard key={card.id} event={eventById(card.id)!} people={card.people} card={card} guest={guest} />));
    case "week": case "tomorrow": case "see_again":
      return part(wide ? shown.length : 1, shown.map((card) => wide
        ? <EventCard key={card.id} event={eventById(card.id)!} people={card.people} card={card} guest={guest} />
        : <ItemRow key={card.id} item={eventById(card.id)!} line={eventLine(eventById(card.id)!, true)} card={card} />), { rows: !wide });
    case "on_now": {
      const event = eventById(shown[0].id)!;
      return part(1, <ActionCard icon="map-pin" title={t("home.onNowTitle", { event: event.title })} note={t("home.onNowNote")}
        action={{ icon: "check", label: t("home.imHere"), run: () => void checkInEvent(event, demo.events).then(() => refreshHome(false), () => {}) }} />);
    }
    case "my_code":
      return part(1, <ActionCard icon="qr-code" title={t("home.codeTitle")} note={t("home.codeNote")} action={{ icon: "qr-code", label: t("home.showCode"), run: showCode }} />);
    case "bring_people":
      return part(1, <ActionCard art={<PeopleArt />} title={t("home.bringPeople")} note={t("home.bringPeopleNote")} action={{ icon: "book-user", label: t("home.chooseApp"), run: bringPeople }} />);
    case "chats": {
      const chats = some(shown.map(({ id }) => demo.conversations.find((chat) => chat.id === id)));
      return chats.length ? part(1, <ChatsCard chats={chats.map((chat) => ({ chat, waiting: isUnanswered(chat) }))} now={now} />) : null;
    }
    case "friends": case "close_friends":
      return part(1, shown.slice(0, 1).map((card) => {
        const post = demo.posts.find(({ id }) => id === card.id)!;
        const author = person(post.authorId);
        return author ? <PostCard key={card.id} post={post} author={author} card={card} now={now} /> : null;
      }));
    default: {
      // One is a large card, two and more are small ones side by side on a phone.
      const people = shown.slice(0, Math.max(columns, 2) * (wide ? 1 : 2));
      const small = !wide && people.length > 1;
      return part(wide ? people.length : 1, people.map((card) => {
        const who = person(card.id)!;
        const line = personLine(kind, card, who, now);
        return small ? <PersonTile key={card.id} person={who} line={line} card={card} /> : <PersonCard key={card.id} person={who} line={line} card={card} />;
      }), { pair: small });
    }
  }
}

/** "What would you like more of?": what comes next behind each row, in one line. */
function More({ more, palette, people: withPeople = true }: { more: { people: string[]; events: string[]; spaces: string[]; posts: string[] }; palette: string; people?: boolean }) {
  const people = some(more.people.map(person)).slice(0, 3);
  const events = some(more.events.map(eventById)).slice(0, 3);
  const spaces = some(more.spaces.map((id) => demo.spaces.find((space) => space.id === id))).slice(0, 3);
  const posts = some(more.posts.map((id) => demo.posts.find((post) => post.id === id))).slice(0, 3);
  const authors = [...new Set(posts.map((post) => post.authorId))].flatMap((id) => person(id) ?? []).slice(0, 2);
  const open = (section: Section) => () => openSection(section, palette);
  const space = spaces.find((one) => opensNow(one, Date.now()));
  return <section className="home-more"><h2>{t("home.moreTitle")}</h2><div>
    {withPeople ? <MoreRow title={t("home.morePeople")} onOpen={open("people")} pictures={people.map((who) => <Face key={who.id} person={who} />)}
      line={people.length > 2 ? t("home.andOthers", { name: firstName(people[0]), other: firstName(people[1]) }) : people.length ? formatList(people.map(firstName)) : t("home.peoplePublic")} /> : null}
    <MoreRow title={t("home.moreEvents")} onOpen={open("events")} pictures={events.map((event) => <ItemPictureView key={event.id} item={event} />)}
      line={events[0] ? t("home.nextEvent", { event: events[0].title, day: eventDay(events[0]) }) : ""} />
    <MoreRow title={t("home.moreSpaces")} onOpen={open("spaces")} pictures={spaces.map((one) => <ItemPictureView key={one.id} item={one} />)}
      line={space ? t("home.isOpen", { space: space.title }) : spaces[0]?.title ?? ""} />
    <MoreRow title={t("home.morePosts")} onOpen={open("posts")} pictures={posts.map((post) => post.image ? <PostPicture key={post.id} post={post} /> : <TypePicture key={post.id} type={pictureType({ category: post.text })} />)}
      line={authors.length ? t("home.fromNames", { names: formatList(authors.map(firstName)) }) : t("home.postsPublic")} />
  </div></section>;
}

/** The search of Home: people, chats, events and spaces this device knows. */
function Results({ query, columns, now }: { query: string; columns: number; now: number }) {
  const known = demo.people.filter((one) => one.connected && matchesSearch(query, one.name, one.privateName ?? "", one.handle)).slice(0, 6);
  const chats = demo.conversations.filter((chat) => chat.group && lastMessageAt(chat) && matchesSearch(query, chat.title)).slice(0, 3);
  const events = demo.events.filter((event) => matchesSearch(query, event.title, event.venue)).slice(0, 6);
  const spaces = demo.spaces.filter((one) => matchesSearch(query, one.title, one.city ?? "")).slice(0, 6);
  const list = (icon: "users" | "message-circle" | "calendar" | "map-pin", title: string, children: ReactNode[]) =>
    children.length ? <HomeSection icon={icon} title={title} span={1} columns={columns} rows>{children}</HomeSection> : null;
  const rows = (items: (EventItem | SpaceItem)[], line: (item: never) => string) => items.map((item) => <ItemRow key={item.id} item={item} line={line(item as never)} />);
  const button = (id: string, picture: ReactNode, title: string, line: string, open: () => void) => <MoreRow key={id} pictures={[picture]} title={title} line={line} onOpen={open} />;
  const count = known.length + chats.length + events.length + spaces.length;
  return <><HomeFilterSheet results={count} /><div className="home-main home-results">{count ? <div className="home-grid">
    {list("users", t("common.people"), known.map((one) => button(one.id, <Face person={one} />, firstName(one), one.currentCity ?? one.homeCity ?? "", () => openPanel({ kind: "profile", id: one.id }))))}
    {list("message-circle", t("common.chats"), chats.map((chat) => button(chat.id, some(chat.personIds.map(person)).slice(0, 1).map((one: Person) => <Face key={one.id} person={one} />), chat.title, chatLine(chat, now), () => openPanel({ kind: "chat", id: chat.id }))))}
    {list("calendar", t("common.events"), rows(events, (event: EventItem) => eventLine(event, true)))}
    {list("map-pin", t("common.spaces"), rows(spaces, (space: SpaceItem) => spaceLine(space, now)))}
  </div> : <p className="home-empty" role="status">{t("home.noResults")}</p>}</div></>;
}

export default function HomePage() {
  useStore();
  useLanguage();
  const guestAccount = useGuestAccount();
  const visitor = !!guestAccount && isVisitor();
  useHome(visitor);
  const root = useRef<HTMLDivElement>(null);
  const [columns, setColumns] = useState(() => columnsFor(typeof window === "undefined" ? 390 : window.innerWidth));
  useLayoutEffect(() => {
    const node = root.current!;
    const measure = () => setColumns(columnsFor(node.clientWidth));
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);
  useEffect(() => {
    if (!checkinState.loaded && !visitor) void loadCheckins();
    void backend().events?.refresh().catch(() => {});
    void backend().spaces?.refresh?.().catch(() => {});
    // The same public list People asks for, with the same coarse city centre and nothing about interests.
    if (REAL_BACKEND && guestAccount) void loadDirectory(publicDirectoryFetch, "public", nearOf(homeCityName(), shownPoint() ?? knownCity(homeCityName())));
  }, [visitor, guestAccount]);
  const now = Date.now();
  const { plan, visitor: start } = homeState;
  const palette = ui.palette;
  const query = ui.search.trim();
  const startMore = useMemo(() => ({
    people: publicPeople().map(({ id }) => id).slice(0, 3),
    events: start ? [...start.week, ...start.next_week] : [], spaces: start?.spaces ?? [], posts: [] as string[],
  }), [start]);
  async function startWithout() {
    try {
      await backend().ensureIdentity?.("profile");
      openPanel({ kind: "profile", id: "me" });
    } catch (error) {
      if (errorCode(error) !== "profile_required") notify(friendlyError(error));
    }
  }
  const words = plan ? greeting(plan.greeting) : null;
  const firstDay = plan?.greeting.kind === "good_to_see_you";
  return <div ref={root} className="home-page" data-columns={columns} data-home={visitor ? "visitor" : plan?.greeting.kind} data-component="HomePage">
    {query ? <Results query={query} columns={columns} now={now} /> : <>
      <HomeFilterSheet near={start?.topics} />
      {visitor ? <HomeStart plan={start} columns={columns} now={now} onSignup={() => guestAccount?.("signup")} onStart={() => void startWithout()}
        more={<More more={startMore} palette={palette} people={false} />} /> : <>
        <header className="home-greeting">{words ? <h1><span>{words.kicker}</span> {words.title}</h1> : null}</header>
        <div className="home-main">
          {plan ? <>
            <div className="home-grid">{plan.sections.map((section) => <PlanPart key={section.kind} section={section} columns={columns} now={now} firstDay={firstDay} guest={!!guestAccount && hasGuestData()} />)}</div>
            <More more={plan.more} palette={palette} />
          </> : homeState.failed ? <More more={{ people: [], events: [], spaces: [], posts: [] }} palette={palette} /> : null}
        </div>
      </>}
    </>}
  </div>;
}
