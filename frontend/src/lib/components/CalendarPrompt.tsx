/**
 * The small "Add to your calendar?" popup after Join or Interested (web only). Apple adds the
 * entry in the background instead (CalendarSync.swift), so there is no counterpart view.
 */
import { addEventToCalendar } from "./EventDetailParts";
import BottomSheet from "./BottomSheet";
import ActionIcon from "./ActionIcon";
import { calendarPrompt, closeCalendarPrompt, googleCalendarUrl } from "#lib/calendar-prompt";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import "./CalendarPrompt.css";

export default function CalendarPrompt() {
  useStore();
  const { event, status } = calendarPrompt;
  if (!event) return null;
  return (
    <BottomSheet heading={t("events.calendarPromptTitle")} onClose={closeCalendarPrompt} data-component="CalendarPrompt" aria-label={t("events.calendarPromptTitle")}>
      <p className="calendar-prompt-event">{event.title}</p>
      <div className="calendar-prompt-actions">
        <button type="button" className="button" onClick={() => { addEventToCalendar(event, false, status); closeCalendarPrompt(); }}>
          <ActionIcon name="calendar" size={20} />{t("events.calendarPromptDownload")}
        </button>
        <a className="button outline" href={googleCalendarUrl(event)} target="_blank" rel="noopener noreferrer" onClick={closeCalendarPrompt}>
          <ActionIcon name="external" size={20} />{t("events.calendarPromptGoogle")}
        </a>
        <button type="button" className="button outline" onClick={closeCalendarPrompt}>{t("events.calendarPromptNotNow")}</button>
      </div>
    </BottomSheet>
  );
}
