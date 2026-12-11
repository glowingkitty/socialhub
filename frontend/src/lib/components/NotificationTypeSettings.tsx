/**
 * Settings → Notifications and reminders: which content notifications you get (New messages,
 * Group messages, Calls, Likes, Comments; all on by default). Accounts keep them on the server
 * for every device (docs/specs/push-notifications.md "Content notifications"); guests and the
 * demo keep them in this browser. The Apple app mirrors this in `NotificationTypeSettingsView.swift`.
 */
import { NOTIFICATION_SWITCHES, type NotificationSwitch, type NotificationSwitches } from "#lib/notification-settings";
import { t, useLanguage } from "#lib/i18n";
import "./ReminderSettings.css";

export interface NotificationTypeSettingsProps {
  switches: NotificationSwitches;
  /** "account": saved for every device; otherwise in this browser only. */
  mode: "account" | "guest" | "demo";
  onChange: (id: NotificationSwitch, on: boolean) => void;
  /** A save that failed (the switches show what is saved). */
  error?: string | null;
}

export default function NotificationTypeSettings(props: NotificationTypeSettingsProps) {
  useLanguage();
  return (
    <div className="reminder-settings notification-types" role="group" aria-label={t("notifications.typesHeading")} data-component="NotificationTypeSettings">
      <p className="heading" data-component="NotificationTypeSettings">{t("notifications.typesHeading")}</p>
      {NOTIFICATION_SWITCHES.map(({ id, labelKey }) => (
        <label key={id} className="call-relay-toggle" data-component="NotificationTypeSettings">
          <input
            type="checkbox"
            role="switch"
            checked={props.switches[id]}
            onChange={(event) => props.onChange(id, event.currentTarget.checked)}
            data-switch={id}
            data-component="NotificationTypeSettings"
          />
          <span data-component="NotificationTypeSettings">{t(labelKey)}</span>
        </label>
      ))}
      <p className="note" data-component="NotificationTypeSettings">
        {props.mode === "account"
          ? t("notifications.typesNoteAccount")
          : t("notifications.typesNoteBrowser")}
      </p>
      {props.error ? <p className="note failed" role="alert" data-component="NotificationTypeSettings">{props.error}</p> : null}
    </div>
  );
}
