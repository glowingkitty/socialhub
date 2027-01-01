import { memo, useDeferredValue, useEffect, useMemo, useState, type ReactNode } from "react";
import { REAL_BACKEND } from "#lib/backend";
import { dayOf, groupSchedule, openingDay, roomOf, shownOn } from "#lib/conference";
import { personById } from "#lib/demo";
import { goingPeople, interestedPeople } from "#lib/event-people";
import { t } from "#lib/i18n";
import { formatDate, formatTime } from "#lib/i18n/format";
import { isOver } from "#lib/joined";
import { DEMO_TODAY } from "#lib/list-groups";
import { useListWindow } from "#lib/list-window";
import { avatarSrc } from "#lib/media";
import { matchesWords, wordText } from "#lib/search-text";
import type { ConferenceSummary, EventItem } from "#lib/types";
import ChoicePills from "./ChoicePills";
import JoinButton from "./JoinButton";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import TicketBadge from "./TicketBadge";
import "./EventSchedule.css";

interface Props {
  sessions: readonly EventItem[];
  onOpen: (id: string) => void;
  conference?: ConferenceSummary;
  /** Sessions can't be saved yet: the conference itself is not marked Going or Interested. */
  locked?: boolean;
  /** A fixed clock, for previews and tests. */
  now?: number;
}

/** One line of the list: a time, or a session with its place among the sessions that start then. */
interface Row { id: string; group: string; running?: boolean; session?: EventItem; position?: number; size?: number }
type Show = "all" | "yours" | "met";
interface Place { day: string; query: string; show: Show; room: string }
/** What a session was opened from, by conference (as long as the app is open). */
const places = new Map<string, Place>();
const metPeople = (session: EventItem) => [...new Set([...goingPeople(session), ...interestedPeople(session)])];

/** What a session is found by, prepared once and not again for every letter. */
const texts = new WeakMap<EventItem, string>();
function textOf(session: EventItem): string {
  let text = texts.get(session);
  if (text === undefined) texts.set(session, text = wordText(session.title, session.host, session.room, session.venue));
  return text;
}

/**
 * A conference's programme (docs/specs/conference-schedules.md, docs/ui/refined `PhSked`): one list
 * by start time, the room only in a session's line. It opens on today; what is over leaves today's
 * list and is only found by searching. Only the sessions near the screen are drawn
 * (lib/list-window.ts): a big conference has over a thousand. Apple: EventScheduleView.swift.
 */
export default memo(function EventSchedule({ sessions, onOpen, conference, locked = false, now: fixed }: Props) {
  // Coming back from a session shows the list it was opened from.
  const place = conference?.id ?? "";
  const [view, setView] = useState<Place>(() => places.get(place) ?? { day: "", query: "", show: "all", room: "" });
  const [searching, setSearching] = useState(!!view.query);
  const change = (part: Partial<Place>) => setView((old) => ({ ...old, ...part }));
  const [clock, setClock] = useState(() => Date.now());
  useEffect(() => {
    const timer = setInterval(() => setClock(Date.now()), 30_000);
    return () => clearInterval(timer);
  }, []);
  const now = fixed ?? (REAL_BACKEND ? clock : DEMO_TODAY.getTime());
  const zone = conference?.timezone ?? "Europe/Berlin";
  const date = (at: string) => formatDate(at, { weekday: "short", day: "numeric", month: "short", timeZone: zone });
  const time = (at: string) => formatTime(at, { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: zone });

  const days = groupSchedule(sessions, zone);
  const today = dayOf(new Date(now).toISOString(), zone);
  const day = days.some((group) => group.day === view.day) ? view.day : openingDay(days, today);
  // The field shows every letter at once; the list follows as soon as it is ready.
  const search = useDeferredValue(searching ? view.query : "").trim();
  const rooms = useMemo(() => [...new Set(sessions.map(roomOf))].filter((room) => room !== null)
    .sort((a, b) => a.localeCompare(b, undefined, { numeric: true })), [sessions]);
  const room = rooms.includes(view.room) ? view.room : "";
  // Made ready in small parts while nobody is typing yet, so the first letter doesn't wait for a thousand texts.
  useEffect(() => {
    let next = 0;
    let timer = setTimeout(function prepare() {
      for (const end = Math.min(next + 60, sessions.length); next < end; next++) textOf(sessions[next]);
      if (next < sessions.length) timer = setTimeout(prepare, 16);
    }, 200);
    return () => clearTimeout(timer);
  }, [sessions]);
  const rows = useMemo((): Row[] => {
    if (search) {
      const matches = matchesWords(search);
      const found = days.flatMap((group) => group.sessions).filter((session) => matches(textOf(session)));
      const ordered = [...found.filter((session) => !isOver(session, now)), ...found.filter((session) => isOver(session, now))];
      return ordered.map((session, index) => ({ id: session.id, group: "", session, position: index + 1, size: ordered.length }));
    }
    const list = shownOn(days, day, today, now).filter((session) => (!room || roomOf(session) === room)
      && (view.show === "all" || (view.show === "yours" ? session.going || session.interested : metPeople(session).length > 0)));
    const times = new Map<string, EventItem[]>();
    for (const session of list) {
      const start = new Date(session.startsAt!).toISOString();
      times.set(start, [...(times.get(start) ?? []), session]);
    }
    return [...times].flatMap(([start, group]): Row[] => [
      { id: `time:${start}`, group: start, running: Date.parse(start) <= now && group.some((session) => !isOver(session, now)) },
      ...group.map((session, index) => ({ id: session.id, group: start, session, position: index + 1, size: group.length })),
    ]);
  }, [day, days, now, room, search, today, view.show]);
  const ids = useMemo(() => rows.map((row) => row.id), [rows]);
  const shown = useListWindow(ids, `schedule:${place}:${search ? `?${search}` : `${day}:${view.show}:${room}`}`, 88);

  const line = ({ session, position, size }: Row & { session: EventItem }, index: number) => {
    const over = isOver(session, now);
    const met = metPeople(session);
    const going = goingPeople(session).length;
    // Said once at the top of the page when the whole conference needs one.
    const ticket = session.ticketRequired && !conference?.ticketRequired;
    const facts = [
      ...(search ? [date(session.startsAt!), session.endsAt ? `${time(session.startsAt!)}–${time(session.endsAt)}` : time(session.startsAt!)] : []),
      roomOf(session) ?? t("events.roomPending"),
      ...(search ? [session.host] : [session.endsAt && t("events.scheduleUntil", { time: time(session.endsAt) })]),
    ].filter(Boolean).join(" · ");
    return <li key={session.id} data-row={index} aria-posinset={position} aria-setsize={size} className={[session.cancelled ? "cancelled" : "", over ? "over" : ""].filter(Boolean).join(" ") || undefined}>
      <div className="event-schedule-session">
        <button type="button" onClick={() => { places.set(place, { ...view, query: searching ? view.query : "" }); onOpen(session.id); }}>
          <strong>{session.title}</strong>
          <span>{facts}</span>
          {met.length ? <span className="event-schedule-met">
            <span>{met.slice(0, 3).map((id) => <img key={id} src={avatarSrc(personById(id))} alt="" />)}</span>
            {going > 1 ? t("events.friendsGoing", { count: going }) : t(going ? "events.familiarGoingOne" : "events.metInterestedOne", { name: personById(met[0]).name.split(" ")[0] })}
          </span> : null}
          {(session.cancelled || ticket || search && over) && <span className="event-schedule-flags">
            {search && over ? <span className="event-schedule-over">{t("events.overShort")}</span> : null}
            {session.cancelled && <span className="event-cancelled">{t("events.cancelled")}</span>}
            {ticket && <TicketBadge />}
          </span>}
        </button>
        {session.cancelled ? null : <JoinButton event={session} round now={fixed} />}
      </div>
    </li>;
  };
  // The drawn rows, one list per start time (a search has one list).
  const lists: ReactNode[] = [];
  for (let index = shown.start; index < shown.end;) {
    const { group } = rows[index];
    const from = index;
    while (index < shown.end && rows[index].group === group) index++;
    const heading = !rows[from].session;
    const items = rows.slice(heading ? from + 1 : from, index);
    const list = items.length ? <ul key={group}>{items.map((row, at) => line(row as Row & { session: EventItem }, index - items.length + at))}</ul> : null;
    lists.push(search ? list : <section key={group} aria-label={time(group)}>
      {heading ? <h3 data-row={from}>{time(group)}{rows[from].running ? <span className="event-schedule-now">{t("events.scheduleNow")}</span> : null}</h3> : null}
      {list}
    </section>);
  }
  return (
    <section className="event-schedule" aria-label={t("events.schedule")}>
      <header>
        <h2>{t("events.schedule")}</h2>
        <RoundButton icon={searching ? "x" : "search"} label={t(searching ? "events.scheduleSearchClose" : "events.scheduleSearch")} size={48} aria-expanded={searching}
          onClick={() => { setSearching(!searching); change({ query: "" }); }} />
      </header>
      {locked && conference && <p className="event-schedule-hint" role="note">{t("events.starNeedsConference", { name: conference.shortName })}</p>}
      {searching ? <input type="search" aria-label={t("events.findSession")} placeholder={t("events.findSession")} value={view.query} autoFocus={!view.query}
        onChange={(event) => change({ query: event.target.value })} /> : null}
      {!search && days.length > 1 && <div className="event-schedule-days" role="group" aria-label={t("events.scheduleDays")}>
        {days.map((group) => (
          <button type="button" key={group.day} aria-pressed={group.day === day} aria-label={date(group.startsAt)} onClick={() => change({ day: group.day })}>
            <span>{formatDate(group.startsAt, { weekday: "short", timeZone: zone })}</span><strong>{formatDate(group.startsAt, { day: "numeric", timeZone: zone })}</strong>
          </button>
        ))}
      </div>}
      {!search && <div className="event-schedule-show">
        <ChoicePills single label={t("events.scheduleShow")} selected={[view.show]} onChange={([show]) => change({ show: show as Show })} choices={[
          { id: "all", label: t("events.scheduleAll"), icon: "calendar-days" }, { id: "yours", label: t("events.scheduleYours"), icon: "check" }, { id: "met", label: t("events.scheduleMet"), icon: "users" }]} />
        {rooms.length > 1 && <label className={room ? "event-schedule-rooms on" : "event-schedule-rooms"}>
          <Lucide name="map-pin" size={18} /><span aria-hidden="true">{room || t("events.scheduleRoom")}</span>
          <select aria-label={t("events.scheduleRoom")} value={room} onChange={(event) => change({ room: event.target.value })}>
            <option value="">{t("events.scheduleAnyRoom")}</option>
            {rooms.map((name) => <option key={name} value={name}>{name}</option>)}
          </select>
        </label>}
      </div>}
      {rows.length ? <div ref={shown.ref} className="event-schedule-list">
        <div style={{ height: shown.before }} />
        {lists}
        <div style={{ height: shown.after }} />
      </div> : <p>{t(!search && view.show === "all" && !room && day === today ? "events.scheduleTodayOver" : "events.noSessions")}</p>}
      {conference && <p className="event-schedule-source">
        <a href={conference.source.url} target="_blank" rel="noopener noreferrer">{conference.source.attribution}</a>
      </p>}
    </section>
  );
});
