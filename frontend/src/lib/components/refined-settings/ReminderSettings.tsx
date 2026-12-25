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
import "../ReminderSettings.css";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsRow, SettingsSection, SettingsValueRow } from "../SettingsRow";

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

/** Reply reminders: the delay as a value row that opens the choices. */
export function ReplyReminderRow(props: Pick<ReminderSettingsProps, "delayMinutes" | "onDelay">) {
  useLanguage();
  return <SettingsValueRow icon={<SettingsGlyph name="clock" />} label={t("notifications.replyRemindersLabel")} testId="reply-reminders"
    value={props.delayMinutes === null ? "off" : String(props.delayMinutes)}
    options={DELAY_CHOICES.map((choice) => ({ value: choice.minutes === null ? "off" : String(choice.minutes), label: delayLabel(choice.minutes), icon: <SettingsGlyph name={choice.minutes === null ? "eyeOff" : "clock"} /> }))}
    onChange={(value) => props.onDelay(value === "off" ? null : Number(value))} />;
}

/** This device: allow notifications (when asked for) and the per-device test. */
export function NotificationDeviceRows(props: ReminderSettingsProps) {
  useLanguage();
  const status = reminderStatus(props);
  return <>
    {status.allow ? <SettingsRow icon={<SettingsGlyph name="bell" />} label={t("notifications.allowNotifications")} trailing="none" onClick={props.onAllow} testId="allow-notifications" /> : null}
    <SettingsRow icon={<SettingsGlyph name="send" />} label={props.test.state === "sending" ? t("notifications.testSending") : t("notifications.testSend")}
      detail={t("settings.psTestDetail")} trailing="none" onClick={props.onTest} disabled={props.test.state === "sending"} testId="send-test-notification" />
    <div id="push-test-result" className="push-test reminder-settings" role="status" aria-live="polite" data-component="ReminderSettings">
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
  </>;
}

/** What the reminder status means right now (for "More about these settings"). */
export function reminderStatusNote(props: ReminderSettingsProps) {
  return `${t("notifications.replyRemindersIntro")} ${reminderStatus(props).note}`;
}

/** Both parts in their sections (component preview). */
export default function ReminderSettings(props: ReminderSettingsProps) {
  useLanguage();
  return <>
    <SettingsSection icon="clock" title={t("settings.psReminders")} more={[{ label: t("notifications.replyRemindersLabel"), text: reminderStatusNote(props) }]}>
      <ReplyReminderRow {...props} />
    </SettingsSection>
    <SettingsSection icon="send" title={t("settings.psThisDevice")}>
      <NotificationDeviceRows {...props} />
    </SettingsSection>
  </>;
}
