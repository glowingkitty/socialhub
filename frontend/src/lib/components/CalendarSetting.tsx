/** Settings → Notifications: "Add joined events to my calendar" (web asks first; Apple adds it itself). */
import { useState } from "react";
import { calendarPromptEnabled, setCalendarPromptEnabled } from "#lib/calendar-prompt";
import { t } from "#lib/i18n";
import "./ReminderSettings.css";

export default function CalendarSetting() {
  const [on, setOn] = useState(calendarPromptEnabled);
  return (
    <div className="reminder-settings" role="group" aria-label={t("events.calendarSetting")} data-component="CalendarSetting">
      <label className="call-relay-toggle" data-component="CalendarSetting">
        <input type="checkbox" role="switch" checked={on} data-testid="calendar-setting"
          onChange={(event) => { setOn(event.currentTarget.checked); setCalendarPromptEnabled(event.currentTarget.checked); }} />
        <span>{t("events.calendarSetting")}</span>
      </label>
      <p className="note" data-component="CalendarSetting">{t("events.calendarSettingNoteWeb")}</p>
    </div>
  );
}
