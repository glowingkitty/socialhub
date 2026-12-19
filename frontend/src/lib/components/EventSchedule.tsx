import { useState } from "react";
import { t } from "#lib/i18n";
import { formatDate, formatTime } from "#lib/i18n/format";
import { groupSchedule, roomOf } from "#lib/conference";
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

/**
 * A conference's programme (docs/specs/conference-schedules.md): by day, then by room; cancelled
 * sessions struck through; a search field over the whole programme; the data source's attribution.
 * Apple: ConferenceSchedule.swift.
 */
export default function EventSchedule({ sessions, onOpen, conference, locked = false }: Props) {
  const [day, setDay] = useState("");
  const [query, setQuery] = useState("");
  const zone = conference?.timezone ?? "Europe/Berlin";
  const date = (session: EventItem) => session.startsAt
    ? formatDate(session.startsAt, { weekday: "short", day: "numeric", month: "short", timeZone: zone })
    : session.date;
  const time = (session: EventItem) => session.startsAt && session.endsAt
    ? [session.startsAt, session.endsAt].map((at) => formatTime(at, { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: zone })).join("–")
    : session.time;
  const days = groupSchedule(sessions, zone);
  const labels = new Map(days.map((group) => [group.day, date({ startsAt: group.startsAt } as EventItem)]));
  const visibleDay = labels.has(day) ? day : days[0]?.day;
  const search = query.trim().toLocaleLowerCase();
  const found = search
    ? sessions.filter((session) => [session.title, session.host, session.venue, session.room].some((value) => value?.toLocaleLowerCase().includes(search)))
    : [];
  const shown = days.find((group) => group.day === visibleDay);
  const row = (session: EventItem, withRoom: boolean) => (
    <li key={session.id} className={session.cancelled ? "cancelled" : undefined}>
      <button type="button" onClick={() => onOpen(session.id)}>
        <strong>{session.title}</strong>
        <span>{[withRoom ? date(session) : "", time(session), withRoom ? roomOf(session) ?? t("events.roomPending") : "", session.host].filter(Boolean).join(" · ")}</span>
        {(session.cancelled || session.ticketRequired) && <span className="event-schedule-flags">
          {session.cancelled && <span className="event-cancelled">{t("events.cancelled")}</span>}
          {session.ticketRequired && <TicketBadge />}
        </span>}
      </button>
    </li>
  );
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
          <button type="button" key={group.day} aria-pressed={group.day === visibleDay} onClick={() => setDay(group.day)}>{labels.get(group.day)}</button>
        ))}
      </div>}
      {search ? (found.length ? <ul>{found.map((session) => row(session, true))}</ul> : <p>{t("events.noSessions")}</p>)
        : shown ? shown.rooms.map((group) => (
          <section key={group.room ?? ""} className="event-schedule-room" aria-label={group.room ?? t("events.roomPending")}>
            <h3>{group.room ?? t("events.roomPending")}</h3>
            <ul>{group.sessions.map((session) => row(session, false))}</ul>
          </section>
        )) : <p>{t("events.noSessions")}</p>}
      {conference && <p className="event-schedule-source">
        <a href={conference.source.url} target="_blank" rel="noopener noreferrer">{conference.source.attribution}</a>
      </p>}
    </section>
  );
}
