/**
 * Settings → Privacy and security: "Always relay calls to hide my IP address"
 * (docs/specs/calls.md). Calls with people you haven't met in person are always relayed.
 * Mirrors `CallRelaySettingView` in the Apple app.
 */
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import { calls, saveRelaySetting } from "#lib/calls/state";
import "./ReminderSettings.css";

export default function CallRelaySetting({ onChange }: { onChange?: (value: boolean) => void }) {
  useStore();
  return (
    <div className="reminder-settings call-relay-setting" role="group" aria-label={t("calls.relayGroup")} data-component="CallRelaySetting">
      <label className="call-relay-toggle" data-component="CallRelaySetting">
        <input
          type="checkbox"
          role="switch"
          checked={calls.alwaysRelay}
          onChange={(event) => {
            const value = event.currentTarget.checked;
            // At once on screen; accounts also sync it (end-to-end encrypted) to their other devices.
            saveRelaySetting(value);
            onChange?.(value);
          }}
        />
        <span>{t("calls.relayToggle")}</span>
      </label>
      <p className="note" data-component="CallRelaySetting">
        {t("calls.relayNote")}
      </p>
    </div>
  );
}
