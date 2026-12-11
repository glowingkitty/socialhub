/**
 * Settings → Privacy → Read receipts (docs/specs/chat-receipts.md): the default for one-to-one
 * chats, off unless turned on (docs/reports/read-receipts-default.md). Each chat can differ in
 * its chat info; groups have one setting for everyone. Native: ReadReceiptSettingsView.swift.
 */
import { useEffect, useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { t } from "#lib/i18n";
import "./MessageRequestSettings.css";

export default function ReadReceiptSettings() {
  const chats = backend().chats;
  const live = REAL_BACKEND && !!chats?.readReceiptDefault && !!chats.setReadReceipts;
  const [on, setOn] = useState<boolean | null>(null);
  const [status, setStatus] = useState("");
  useEffect(() => {
    if (!live) return;
    let active = true;
    chats!.readReceiptDefault!().then((value) => active && setOn(value), (error) => active && setStatus(friendlyError(error, t("privacy.loadSettingFailed"))));
    return () => { active = false; };
  }, [live]);
  if (!live) return null;

  async function change(next: boolean) {
    setStatus("");
    const before = on;
    setOn(next);
    try {
      await chats!.setReadReceipts!("default", undefined, next);
      setStatus(t("privacy.saved"));
    } catch (error) {
      setOn(before);
      setStatus(friendlyError(error, t("privacy.saveSettingFailed")));
    }
  }
  return (
    <div className="message-request-settings" role="group" aria-labelledby="read-receipt-settings-title" data-component="ReadReceiptSettings">
      <h3 id="read-receipt-settings-title">{t("privacy.readReceiptsTitle")}</h3>
      <label className="toggle-row">
        <input type="checkbox" checked={on ?? false} disabled={on === null} onChange={(event) => void change(event.currentTarget.checked)} data-testid="read-receipts-default" />
        <span>{t("privacy.readReceiptsToggle")}</span>
      </label>
      <p className="note">{t("privacy.readReceiptsHelp")}</p>
      <p className="status" role="status">{status}</p>
    </div>
  );
}
