/**
 * Settings → Notifications and reminders: which content notifications you get (New messages,
 * Group messages, Calls, Likes, Comments; all on by default). Accounts keep them on the server
 * for every device (docs/specs/push-notifications.md "Content notifications"); guests and the
 * demo keep them in this browser. The Apple app mirrors this in `NotificationTypeSettingsView.swift`.
 */
import { NOTIFICATION_SWITCHES, type NotificationSwitch, type NotificationSwitches } from "#lib/notification-settings";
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
  return (
    <div className="reminder-settings notification-types" role="group" aria-label="Notify me about" data-component="NotificationTypeSettings">
      <p className="heading" data-component="NotificationTypeSettings">{"Notify me about"}</p>
      {NOTIFICATION_SWITCHES.map(({ id, label }) => (
        <label key={id} className="call-relay-toggle" data-component="NotificationTypeSettings">
          <input
            type="checkbox"
            role="switch"
            checked={props.switches[id]}
            onChange={(event) => props.onChange(id, event.currentTarget.checked)}
            data-switch={id}
            data-component="NotificationTypeSettings"
          />
          <span data-component="NotificationTypeSettings">{label}</span>
        </label>
      ))}
      <p className="note" data-component="NotificationTypeSettings">
        {props.mode === "account"
          ? "On all your devices. Previews are end-to-end encrypted: only your devices can read who wrote and what. Muted chats never notify."
          : "In this browser. Muted chats never notify."}
      </p>
      {props.error ? <p className="note failed" role="alert" data-component="NotificationTypeSettings">{props.error}</p> : null}
    </div>
  );
}
