import { memo, useDeferredValue, useEffect, useMemo, useState, type ReactNode } from "react";
import { t } from "#lib/i18n";
import { formatDate, formatTime } from "#lib/i18n/format";
import { groupSchedule, roomOf } from "#lib/conference";
import { useListWindow } from "#lib/list-window";
import { matchesWords, wordText } from "#lib/search-text";
import type { ConferenceSummary, EventItem } from "#lib/types";
import TicketBadge from "./TicketBadge";
import "./EventSchedule.css";

interface Props {
  sessions: readonly EventItem[];
  onOpen: (id: string) => void;
  conference?: ConferenceSummary;
  /** Sessions can't be starred yet: the conference itself is not marked Going or Interested. */
  locked?: boolean;
}

/** One line of the list: a room's name or a session with its place among the room's sessions. */
interface Row { id: string; group: string; heading?: string; session?: EventItem; position?: number; size?: number }
/** What a session is found by, prepared once and not again for every letter. */
const texts = new WeakMap<EventItem, string>();
function textOf(session: EventItem): string {
  let text = texts.get(session);
  if (text === undefined) texts.set(session, text = wordText(session.title, session.host, session.room, session.venue));
  return text;
}
/** The day and search a session was opened from, by conference (as long as the app is open). */
const places = new Map<string, { day: string; query: string }>();

/**
 * A conference's programme (docs/specs/conference-schedules.md): by day, then by room; cancelled
 * sessions struck through; a search field over the whole programme; the data source's attribution.
 * Only the sessions near the screen are drawn (lib/list-window.ts): a big conference has over a
 * thousand. `memo`: a swipe between the event's sections draws every frame, the programme stays.
 * Apple: ConferenceSchedule.swift.
 */
export default memo(function EventSchedule({ sessions, onOpen, conference, locked = false }: Props) {
  // Coming back from a session shows the day and the search it was opened from.
  const place = conference?.id ?? "";
  const [day, setDay] = useState(() => places.get(place)?.day ?? "");
  const [query, setQuery] = useState(() => places.get(place)?.query ?? "");
  const zone = conference?.timezone ?? "Europe/Berlin";
  const date = (session: EventItem) => session.startsAt
    ? formatDate(session.startsAt, { weekday: "short", day: "numeric", month: "short", timeZone: zone })
    : session.date;
  const time = (session: EventItem) => session.startsAt && session.endsAt
    ? [session.startsAt, session.endsAt].map((at) => formatTime(at, { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: zone })).join("–")
    : session.time;
  const days = groupSchedule(sessions, zone);
  const visibleDay = days.some((group) => group.day === day) ? day : days[0]?.day;
  // The field shows every letter at once; the list follows as soon as it is ready.
  const search = useDeferredValue(query).trim();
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
      const found = sessions.filter((session) => matches(textOf(session)));
      return found.map((session, index) => ({ id: session.id, group: "", session, position: index + 1, size: found.length }));
    }
    return (days.find((group) => group.day === visibleDay)?.rooms ?? []).flatMap(({ room, sessions: list }): Row[] => [
      { id: `room:${room ?? ""}`, group: room ?? "", heading: room ?? t("events.roomPending") },
      ...list.map((session, index) => ({ id: session.id, group: room ?? "", session, position: index + 1, size: list.length })),
    ]);
  }, [days, search, sessions, visibleDay]);
  const ids = useMemo(() => rows.map((row) => row.id), [rows]);
  const shown = useListWindow(ids, `schedule:${place}:${search ? `?${search}` : visibleDay}`, 72);

  const line = ({ session, position, size }: Row & { session: EventItem }, index: number) => (
    <li key={session.id} data-row={index} aria-posinset={position} aria-setsize={size} className={session.cancelled ? "cancelled" : undefined}>
      <button type="button" onClick={() => { places.set(place, { day, query }); onOpen(session.id); }}>
        <strong>{session.title}</strong>
        <span>{[search ? date(session) : "", time(session), search ? roomOf(session) ?? t("events.roomPending") : "", session.host].filter(Boolean).join(" · ")}</span>
        {(session.cancelled || session.ticketRequired) && <span className="event-schedule-flags">
          {session.cancelled && <span className="event-cancelled">{t("events.cancelled")}</span>}
          {session.ticketRequired && <TicketBadge />}
        </span>}
      </button>
    </li>
  );
  // The drawn rows, one list per room (a search has one list).
  const lists: ReactNode[] = [];
  for (let index = shown.start; index < shown.end;) {
    const { group } = rows[index];
    const from = index;
    while (index < shown.end && rows[index].group === group) index++;
    const heading = rows[from].heading;
    const items = rows.slice(heading ? from + 1 : from, index);
    const list = items.length ? <ul key={group}>{items.map((row, at) => line(row as Row & { session: EventItem }, index - items.length + at))}</ul> : null;
    lists.push(search ? list : <section key={group} className="event-schedule-room" aria-label={group || t("events.roomPending")}>
      {heading ? <h3 data-row={from}>{heading}</h3> : null}
      {list}
    </section>);
  }
  return (
    <section className="event-schedule" aria-label={t("events.schedule")}>
      <h2>{t("events.schedule")}</h2>
      {locked && conference && <p className="event-schedule-hint" role="note">{t("events.starNeedsConference", { name: conference.shortName })}</p>}
      <label>
        {t("events.findSession")}
        <input type="search" value={query} onChange={(event) => setQuery(event.target.value)} />
      </label>
      {!search && days.length > 1 && <div className="event-schedule-days" aria-label={t("events.scheduleDays")}>
        {days.map((group) => (
          <button type="button" key={group.day} aria-pressed={group.day === visibleDay} onClick={() => setDay(group.day)}>{date({ startsAt: group.startsAt } as EventItem)}</button>
        ))}
      </div>}
      {rows.length ? <div ref={shown.ref} className="event-schedule-list">
        <div style={{ height: shown.before }} />
        {lists}
        <div style={{ height: shown.after }} />
      </div> : <p>{t("events.noSessions")}</p>}
      {conference && <p className="event-schedule-source">
        <a href={conference.source.url} target="_blank" rel="noopener noreferrer">{conference.source.attribution}</a>
      </p>}
    </section>
  );
});
