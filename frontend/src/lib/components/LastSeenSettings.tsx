/**
 * Settings → Privacy → Last active (docs/specs/last-seen.md): "Show when I was last active", on
 * by default and mutual. Takes effect at once. Native: LastSeenSettingsView.swift.
 */
import { useEffect, useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { t } from "#lib/i18n";
import { lastSeenState, setDemoLastSeen } from "#lib/last-seen";
import "./MessageRequestSettings.css";

export default function LastSeenSettings() {
  const chats = backend().chats;
  const live = REAL_BACKEND && !!chats?.lastSeenSetting && !!chats.setLastSeen;
  const [on, setOn] = useState<boolean | null>(REAL_BACKEND ? null : lastSeenState.enabled);
  const [status, setStatus] = useState("");
  useEffect(() => {
    if (!live) return;
    let active = true;
    chats!.lastSeenSetting!().then((value) => active && setOn(value), (error) => active && setStatus(friendlyError(error, t("privacy.loadSettingFailed"))));
    return () => { active = false; };
  }, [live]);
  if (REAL_BACKEND && !live) return null;

  async function change(next: boolean) {
    setStatus("");
    const before = on;
    setOn(next);
    try {
      if (live) await chats!.setLastSeen!(next);
      else setDemoLastSeen(next);
      setStatus(t("privacy.saved"));
    } catch (error) {
      setOn(before);
      setStatus(friendlyError(error, t("privacy.saveSettingFailed")));
    }
  }
  return (
    <div className="message-request-settings" role="group" aria-labelledby="last-seen-settings-title" data-component="LastSeenSettings">
      <h3 id="last-seen-settings-title">{t("privacy.lastSeenTitle")}</h3>
      <label className="toggle-row">
        <input type="checkbox" checked={on ?? false} disabled={on === null} onChange={(event) => void change(event.currentTarget.checked)} data-testid="last-seen-setting" />
        <span>{t("privacy.lastSeenToggle")}</span>
      </label>
      <p className="note">{t("privacy.lastSeenHelp")}</p>
      <p className="status" role="status">{status}</p>
    </div>
  );
}
