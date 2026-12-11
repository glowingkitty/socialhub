/**
 * Settings → Reply reminders: the delay (Off, 1 hour … 1 week; default 2 days) and what this
 * browser can do while SocialHub is closed. Notification permission is asked only from here
 * ("Allow notifications", or turning reminders on) or when you set your first reminder.
 * "Send test notification" pushes every device of the account and lists each one's result
 * (docs/specs/push-notifications.md).
 * The Apple app mirrors this in `ReminderSettingsView.swift`.
 */
import { t, useLanguage } from "#lib/i18n";
import { DELAY_CHOICES, delayLabel, reminderStatus, type ReminderMode } from "#lib/reply-reminders";
import type { PushSupport } from "#lib/web-push";
import type { PushTestView } from "#lib/push-test";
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
  /** The last "Send test notification" and its per-device result. */
  test: PushTestView;
  onTest: () => void;
}

export default function ReminderSettings(props: ReminderSettingsProps) {
  useLanguage();
  const status = reminderStatus(props);
  return (
    <div className="reminder-settings" role="group" aria-label={t("notifications.replyRemindersLabel")} data-component="ReminderSettings">
      <label data-component="ReminderSettings">
        {t("notifications.replyRemindersLabel")}
        <select
          aria-label={t("notifications.replyRemindersLabel")}
          value={props.delayMinutes === null ? "off" : String(props.delayMinutes)}
          onChange={(event) => props.onDelay(event.currentTarget.value === "off" ? null : Number(event.currentTarget.value))}
          data-component="ReminderSettings"
        >
          {DELAY_CHOICES.map((choice) => (
            <option key={String(choice.minutes)} value={choice.minutes === null ? "off" : String(choice.minutes)}>
              {delayLabel(choice.minutes)}
            </option>
          ))}
        </select>
      </label>
      <p className="note" data-component="ReminderSettings">
        {t("notifications.replyRemindersIntro")}{" "}
        {status.note}
      </p>
      {status.allow ? (
        <button type="button" className="allow" onClick={props.onAllow} data-component="ReminderSettings">
          {t("notifications.allowNotifications")}
        </button>
      ) : null}
      <button
        type="button"
        className="allow test"
        onClick={props.onTest}
        disabled={props.test.state === "sending"}
        aria-describedby="push-test-result"
        data-component="ReminderSettings"
      >
        {props.test.state === "sending" ? t("notifications.testSending") : t("notifications.testSend")}
      </button>
      <div id="push-test-result" className="push-test" role="status" aria-live="polite" data-component="ReminderSettings">
        {props.test.state === "idle" ? (
          <p className="note" data-component="ReminderSettings">{t("notifications.testIdle")}</p>
        ) : null}
        {props.test.state === "error" ? (
          <p className="note failed" data-component="ReminderSettings">{props.test.message}</p>
        ) : null}
        {props.test.state === "done" ? (
          <>
            {props.test.lines.length ? (
              <ul data-component="ReminderSettings">
                {props.test.lines.map((line, index) => (
                  <li key={`${line.label}-${index}`} className={line.ok ? "ok" : "failed"} data-component="ReminderSettings">
                    <strong>{line.label}</strong>
                    <span>{line.status}</span>
                  </li>
                ))}
              </ul>
            ) : null}
            {props.test.note ? <p className="note" data-component="ReminderSettings">{props.test.note}</p> : null}
          </>
        ) : null}
      </div>
    </div>
  );
}
