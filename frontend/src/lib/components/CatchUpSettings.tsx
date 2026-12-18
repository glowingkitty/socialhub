/**
 * Settings → Notifications → Catch-up reminders (docs/specs/catch-up-nudges.md): on by default.
 * On the web the suggestion shows in Chats (no local notifications); the choice syncs to the
 * account's other devices. Native: CatchUpSettingsView.swift.
 */
import { catchUp, isNever, setCatchUpEnabled, setCatchUpNever } from "#lib/catch-up";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import "./CatchUpSettings.css";

export default function CatchUpSettings() {
  useStore();
  return (
    <div className="catch-up-settings" role="group" aria-labelledby="catch-up-settings-title" data-component="CatchUpSettings">
      <label className="toggle-row">
        <input type="checkbox" checked={catchUp.state.enabled} onChange={(event) => setCatchUpEnabled(event.currentTarget.checked)} data-testid="catch-up-switch" />
        <span id="catch-up-settings-title">{t("notifications.catchUpTitle")}</span>
      </label>
      <p className="note">{t("notifications.catchUpNote")}</p>
    </div>
  );
}

/** On a person's or contact's profile: stop suggesting them. */
export function CatchUpNever({ id }: { id: string }) {
  useStore();
  return (
    <div className="catch-up-settings" data-component="CatchUpSettings">
      <label className="toggle-row">
        <input type="checkbox" checked={isNever(catchUp.state, id)} onChange={(event) => setCatchUpNever(id, event.currentTarget.checked)} data-testid="catch-up-never" />
        <span>{t("notifications.catchUpNever")}</span>
      </label>
    </div>
  );
}
