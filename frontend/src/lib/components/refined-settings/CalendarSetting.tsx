/** Settings → Notifications: "Add joined events to my calendar" (web asks first; Apple adds it itself). */
import { useState } from "react";
import { calendarPromptEnabled, setCalendarPromptEnabled } from "#lib/calendar-prompt";
import { t } from "#lib/i18n";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSwitchRow } from "../SettingsRow";

export default function CalendarSetting() {
  const [on, setOn] = useState(calendarPromptEnabled);
  return <SettingsSwitchRow icon={<SettingsGlyph name="calendar" />} label={t("settings.psCalendar")} detail={t("settings.psCalendarDetail")}
    checked={on} testId="calendar-setting" onChange={(next) => { setOn(next); setCalendarPromptEnabled(next); }} />;
}
