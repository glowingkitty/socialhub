import { useState } from "react";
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
  const days = new Map<string, string>();
  for (const session of sessions) {
    if (session.startsAt) days.set(conferenceDay(session.startsAt), session.date);
  }
  const visibleDay = days.has(day) ? day : days.keys().next().value;
  const search = query.trim().toLocaleLowerCase();
  const visible = sessions.filter((session) => search
    ? [session.title, session.host, session.venue].some((value) => value?.toLocaleLowerCase().includes(search))
    : session.startsAt && conferenceDay(session.startsAt) === visibleDay);
  return (
    <section className="event-schedule" aria-label="Schedule">
      <h2>Schedule</h2>
      <label>
        Find a session
        <input type="search" value={query} onChange={(event) => setQuery(event.target.value)} />
      </label>
      {!search && days.size > 1 && <div className="event-schedule-days" aria-label="Schedule days">
        {[...days].map(([key, label]) => (
          <button type="button" key={key} aria-pressed={key === visibleDay} onClick={() => setDay(key)}>{label}</button>
        ))}
      </div>}
      {visible.length ? <ul>
        {visible.map((session) => <li key={session.id}>
          <button type="button" onClick={() => onOpen(session.id)}>
            <strong>{session.title}</strong>
            <span>{[search ? session.date : "", session.time, session.venue || "Room to be announced", session.host].filter(Boolean).join(" · ")}</span>
          </button>
        </li>)}
      </ul> : <p>No sessions found.</p>}
    </section>
  );
}
