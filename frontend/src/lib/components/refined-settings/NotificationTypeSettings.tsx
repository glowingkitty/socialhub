/**
 * Settings → Notifications and reminders: which content notifications you get (New messages,
 * Group messages, Calls, Likes, Comments; all on by default). Accounts keep them on the server
 * for every device (docs/specs/push-notifications.md "Content notifications"); guests and the
 * demo keep them in this browser. The Apple app mirrors this in `NotificationTypeSettingsView.swift`.
 */
import { NOTIFICATION_SWITCHES, type NotificationSwitch, type NotificationSwitches } from "#lib/notification-settings";
import { t, useLanguage } from "#lib/i18n";
import "../ReminderSettings.css";
import SettingsGlyph, { type SettingsGlyphName } from "../SettingsGlyph";
import { SettingsSwitchRow } from "../SettingsRow";

const ICONS: Record<NotificationSwitch, SettingsGlyphName> = { messages: "chat", groups: "group", calls: "call", likes: "heart", comments: "comment" };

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
    <>
      {NOTIFICATION_SWITCHES.map(({ id, labelKey }) => (
        <SettingsSwitchRow key={id} icon={<SettingsGlyph name={ICONS[id]} />} label={t(labelKey)} testId={`notify-${id}`}
          checked={props.switches[id]} onChange={(on) => props.onChange(id, on)} />
      ))}
      {props.error ? <p className="settings-status" role="alert" data-component="NotificationTypeSettings">{props.error}</p> : null}
    </>
  );
}

/** The note for "More about these settings". */
export function notificationTypesNote(mode: NotificationTypeSettingsProps["mode"]) {
  return mode === "account" ? t("notifications.typesNoteAccount") : t("notifications.typesNoteBrowser");
}
