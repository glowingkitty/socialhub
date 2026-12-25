/**
 * Settings → Privacy and security: "Always relay calls to hide my IP address"
 * (docs/specs/calls.md). Calls with people you haven't met in person are always relayed.
 * Mirrors `CallRelaySettingView` in the Apple app.
 */
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import { calls, saveRelaySetting } from "#lib/calls/state";
import "../ReminderSettings.css";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSwitchRow } from "../SettingsRow";

export default function CallRelaySetting({ onChange }: { onChange?: (value: boolean) => void }) {
  useStore();
  return (
    <SettingsSwitchRow icon={<SettingsGlyph name="shield" />} label={t("settings.psRelay")} detail={t("settings.psRelayDetail")}
      checked={calls.alwaysRelay} testId="call-relay"
      onChange={(value) => {
        // At once on screen; accounts also sync it (end-to-end encrypted) to their other devices.
        saveRelaySetting(value);
        onChange?.(value);
      }} />
  );
}
