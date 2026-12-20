/**
 * "Add to your calendar?" after Join or Interested (web). Nothing downloads on its own: the popup
 * offers the calendar file or a prefilled Google Calendar link. Settings → Notifications turns the
 * popup off. Apple adds the entry by itself, add-only (CalendarSync.swift).
 */
import { observable } from "./store";
import type { EventItem } from "./types";

export type CalendarStatus = "going" | "interested";
const KEY = "socialhub-calendar-prompt";

export const calendarPrompt = observable({ event: null as EventItem | null, status: "going" as CalendarStatus });

export function calendarPromptEnabled(): boolean {
  // The automated tests start with the popup off, so it never covers the flow they check;
  // calendar-prompt.spec.ts turns it on.
  try { return (localStorage.getItem(KEY) ?? (import.meta.env.VITE_SOCIALHUB_TEST ? "off" : "on")) !== "off"; } catch { return true; }
}
export function setCalendarPromptEnabled(on: boolean) {
  try { localStorage.setItem(KEY, on ? "on" : "off"); } catch { /* storage unavailable */ }
}

/** Asks once per answer; never on its own download. A no-op when the setting is off. */
export function askCalendar(event: EventItem, status: CalendarStatus) {
  if (!calendarPromptEnabled()) return;
  calendarPrompt.event = event;
  calendarPrompt.status = status;
}
export function closeCalendarPrompt() { calendarPrompt.event = null; }

/** A prefilled "new event" link of Google Calendar (times in UTC). */
export function googleCalendarUrl(event: EventItem): string {
  const utc = (value: string) => new Date(value).toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
  const start = event.startsAt ?? new Date().toISOString();
  const end = event.endsAt ?? start;
  const query = new URLSearchParams({
    action: "TEMPLATE", text: event.title, dates: `${utc(start)}/${utc(end)}`,
    details: event.description ?? "", location: event.address || event.body?.online?.url || "",
  });
  return `https://calendar.google.com/calendar/render?${query}`;
}
