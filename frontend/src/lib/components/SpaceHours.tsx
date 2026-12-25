import { useMemo } from "react";
import { barHeight, nextOpening, parseOpeningHours, type Hours, type OpeningWeek } from "#lib/opening-hours";
import { t, useLanguage } from "#lib/i18n";
import { formatDate, formatList } from "#lib/i18n/format";
import Lucide from "./Lucide";
import "./OpenedItem.css";

// 2024-01-01 was a Monday.
const dayName = (day: number, weekday: "long" | "narrow") => formatDate(new Date(2024, 0, 1 + day), { weekday });
const clock = (minutes: number) => `${String(Math.floor(minutes / 60) % 24).padStart(2, "0")}:${String(minutes % 60).padStart(2, "0")}`;
const span = (hours: Hours) => hours.end - hours.start === 1440 ? t("spaces.allDay") : `${clock(hours.start)} – ${clock(hours.end)}`;

/** Seven small bars, higher for longer days. */
export function WeekBars({ week }: { week: OpeningWeek }) {
  return <span className="hours-week" role="img" aria-label={t("spaces.openOn", { days: formatList(week.flatMap((entry, day) => entry ? [dayName(day, "long")] : [])) })}>
    {week.map((entry, day) => <span key={day} data-open={entry ? "" : undefined}>
      <i style={{ "--bar": `${barHeight(entry)}px` } as React.CSSProperties} />{dayName(day, "narrow")}
    </span>)}
  </span>;
}

/** Opening hours under a space's name: when it opens next and the week as seven small bars; its own words when they aren't days. */
export default function SpaceHours({ hours, onOpen, now = new Date() }: { hours: string; onOpen: () => void; now?: Date }) {
  useLanguage();
  const week = useMemo(() => parseOpeningHours(hours), [hours]);
  if (!hours.trim()) return null;
  const next = week && nextOpening(week, now);
  if (!week || !next) return <span className="opened-fact" data-component="SpaceHours"><Lucide name="clock" size={18} />{hours}</span>;
  return <button type="button" className="hours-card" onClick={onOpen} data-component="SpaceHours">
    <span>
      <strong>{next.open ? t("spaces.openNow") : next.in === 0 ? t("spaces.opensToday") : t("spaces.opensDay", { day: dayName(next.day, "long") })}</strong>
      <span className="hours-card-time">{span(next.hours)}</span>
    </span>
    <WeekBars week={week} />
  </button>;
}

/** The whole week in words, today marked. */
export function HoursList({ hours, now = new Date() }: { hours: string; now?: Date }) {
  const week = parseOpeningHours(hours);
  if (!week) return <p className="opened-text">{hours}</p>;
  const today = (now.getDay() + 6) % 7;
  return <dl className="hours-list">{week.map((entry, day) => <div key={day} data-today={day === today ? "" : undefined}>
    <dt>{dayName(day, "long")}</dt><dd>{entry ? span(entry) : t("spaces.closed")}</dd>
  </div>)}</dl>;
}
