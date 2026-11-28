/**
 * Settings → Reply reminders: the delay (Off, 1 hour … 1 week; default 2 days) and what this
 * browser can do while SocialHub is closed. Notification permission is asked only from here
 * ("Allow notifications", or turning reminders on) or when you set your first reminder.
 * The Apple app mirrors this in `ReminderSettingsView.swift`.
 */
import { DELAY_CHOICES, reminderStatus, type ReminderMode } from "#lib/reply-reminders";
import type { PushSupport } from "#lib/web-push";
import "./ReminderSettings.css";

export type { ReminderMode };
export interface ReminderSettingsProps {
  delayMinutes: number | null;
  support: PushSupport;
  permission: NotificationPermission | "unsupported";
  mode: ReminderMode;
  /** This browser gets the account's reminders while SocialHub is closed. */
  subscribed: boolean;
  onDelay: (minutes: number | null) => void;
  onAllow: () => void;
}

export default function ReminderSettings(props: ReminderSettingsProps) {
  const status = reminderStatus(props);
  return (
    <div className="reminder-settings" role="group" aria-label="Reply reminders" data-component="ReminderSettings">
      <label data-component="ReminderSettings">
        {"Reply reminders"}
        <select
          aria-label="Reply reminders"
          value={props.delayMinutes === null ? "off" : String(props.delayMinutes)}
          onChange={(event) => props.onDelay(event.currentTarget.value === "off" ? null : Number(event.currentTarget.value))}
          data-component="ReminderSettings"
        >
          {DELAY_CHOICES.map((choice) => (
            <option key={choice.label} value={choice.minutes === null ? "off" : String(choice.minutes)}>
              {choice.label}
            </option>
          ))}
        </select>
      </label>
      <p className="note" data-component="ReminderSettings">
        {"When someone is waiting for your reply and you haven’t set a reminder for that chat. "}
        {status.note}
      </p>
      {status.allow ? (
        <button type="button" className="allow" onClick={props.onAllow} data-component="ReminderSettings">
          {"Allow notifications"}
        </button>
      ) : null}
    </div>
  );
}
