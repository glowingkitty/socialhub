/**
 * Settings → Privacy → Read receipts (docs/specs/chat-receipts.md): the default for one-to-one
 * chats, off unless turned on (docs/reports/read-receipts-default.md). Each chat can differ in
 * its chat info; groups have one setting for everyone. Native: ReadReceiptSettingsView.swift.
 */
import { useEffect, useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { t } from "#lib/i18n";
import "../MessageRequestSettings.css";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsStatus, SettingsSwitchRow } from "../SettingsRow";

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
    <>
      <SettingsSwitchRow icon={<SettingsGlyph name="seen" />} label={t("settings.psReadReceipts")} detail={t("settings.psReadReceiptsDetail")}
        checked={on ?? false} disabled={on === null} onChange={(next) => void change(next)} testId="read-receipts-default" />
      <SettingsStatus>{status}</SettingsStatus>
    </>
  );
}
