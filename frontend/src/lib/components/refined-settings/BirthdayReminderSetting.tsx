/**
 * Settings → Notifications → Birthday reminders (docs/specs/birthdays.md): one switch, saved with
 * the own-birthday preferences. Native: BirthdayReminderSettingView.
 */
import { useEffect, useState } from "react";
import { t } from "#lib/i18n";
import { loadOwnBirthday, saveOwnBirthday } from "#lib/own-birthday";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSwitchRow } from "../SettingsRow";

export function BirthdayReminderSetting() {
  const [on, setOn] = useState(true);
  const [error, setError] = useState("");
  useEffect(() => { void loadOwnBirthday().then((value) => setOn(value.reminders), () => undefined); }, []);
  return (
    <>
      <SettingsSwitchRow icon={<SettingsGlyph name="cake" />} label={t("notifications.birthdayRemindersTitle")} detail={t("settings.psBirthdayDetail")}
        checked={on} testId="birthday-reminders" onChange={(next) => {
          setError("");
          void saveOwnBirthday({ reminders: next }).then((value) => setOn(value.reminders), (err: Error) => setError(err.message));
        }} />
      {error ? <p className="settings-status" role="alert">{error}</p> : null}
    </>
  );
}
