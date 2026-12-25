/**
 * Settings → Notifications → Catch-up reminders (docs/specs/catch-up-nudges.md): one switch.
 * Native: CatchUpSettingsView.
 */
import { catchUp, setCatchUpEnabled } from "#lib/catch-up";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSwitchRow } from "../SettingsRow";

export default function CatchUpReminderSetting() {
  useStore();
  return <SettingsSwitchRow icon={<SettingsGlyph name="catchUp" />} label={t("notifications.catchUpTitle")} detail={t("settings.psCatchUpDetail")}
    checked={catchUp.state.enabled} onChange={setCatchUpEnabled} testId="catch-up-switch" />;
}
