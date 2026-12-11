import { useState } from "react";
import { t } from "#lib/i18n";
import { formatDate, formatTime } from "#lib/i18n/format";
import { conferenceDay } from "#lib/conference-schedule";
import type { EventItem } from "#lib/types";
import "./EventSchedule.css";

interface Props {
  sessions: readonly EventItem[];
  onOpen: (id: string) => void;
}

export default function EventSchedule({ sessions, onOpen }: Props) {
  const [day, setDay] = useState("");
  const [query, setQuery] = useState("");
  const zone = "Europe/Berlin";
  const date = (session: EventItem) => session.startsAt
    ? formatDate(session.startsAt, { weekday: "short", day: "numeric", month: "short", timeZone: zone })
    : session.date;
  const time = (session: EventItem) => session.startsAt && session.endsAt
    ? [session.startsAt, session.endsAt].map((at) => formatTime(at, { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: zone })).join("–")
    : session.time;
  const days = new Map<string, string>();
  for (const session of sessions) {
    if (session.startsAt) days.set(conferenceDay(session.startsAt), date(session));
  }
  const visibleDay = days.has(day) ? day : days.keys().next().value;
  const search = query.trim().toLocaleLowerCase();
  const visible = sessions.filter((session) => search
    ? [session.title, session.host, session.venue].some((value) => value?.toLocaleLowerCase().includes(search))
    : session.startsAt && conferenceDay(session.startsAt) === visibleDay);
  return (
    <section className="event-schedule" aria-label={t("events.schedule")}>
      <h2>{t("events.schedule")}</h2>
      <label>
        {t("events.findSession")}
        <input type="search" value={query} onChange={(event) => setQuery(event.target.value)} />
      </label>
      {!search && days.size > 1 && <div className="event-schedule-days" aria-label={t("events.scheduleDays")}>
        {[...days].map(([key, label]) => (
          <button type="button" key={key} aria-pressed={key === visibleDay} onClick={() => setDay(key)}>{label}</button>
        ))}
      </div>}
      {visible.length ? <ul>
        {visible.map((session) => <li key={session.id}>
          <button type="button" onClick={() => onOpen(session.id)}>
            <strong>{session.title}</strong>
            <span>{[search ? date(session) : "", time(session), session.venue || t("events.roomPending"), session.host].filter(Boolean).join(" · ")}</span>
          </button>
        </li>)}
      </ul> : <p>{t("events.noSessions")}</p>}
    </section>
  );
}
