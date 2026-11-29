/**
 * Settings → Privacy and security: "Always relay calls to hide my IP address"
 * (docs/specs/calls.md). Calls with people you haven't met in person are always relayed.
 * Mirrors `CallRelaySettingView` in the Apple app.
 */
import { useStore } from "#lib/store";
import { calls, saveRelaySetting } from "#lib/calls/state";
import "./ReminderSettings.css";

export default function CallRelaySetting({ onChange }: { onChange?: (value: boolean) => void }) {
  useStore();
  return (
    <div className="reminder-settings call-relay-setting" role="group" aria-label="Calls" data-component="CallRelaySetting">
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
        <span>Always relay calls to hide my IP address</span>
      </label>
      <p className="note" data-component="CallRelaySetting">
        Calls with people you haven’t met in person always go through SocialHub’s relay, so neither of you
        learns the other’s IP address. Turn this on to relay every call. Relayed calls stay end-to-end
        encrypted; the relay only passes on scrambled audio.
      </p>
    </div>
  );
}
