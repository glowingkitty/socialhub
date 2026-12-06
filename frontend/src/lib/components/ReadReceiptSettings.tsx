/**
 * Settings → Privacy → Read receipts (docs/specs/chat-receipts.md): the default for one-to-one
 * chats, off unless turned on (docs/reports/read-receipts-default.md). Each chat can differ in
 * its chat info; groups have one setting for everyone. Native: ReadReceiptSettingsView.swift.
 */
import { useEffect, useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import "./MessageRequestSettings.css";

export default function ReadReceiptSettings() {
  const chats = backend().chats;
  const live = REAL_BACKEND && !!chats?.readReceiptDefault && !!chats.setReadReceipts;
  const [on, setOn] = useState<boolean | null>(null);
  const [status, setStatus] = useState("");
  useEffect(() => {
    if (!live) return;
    let active = true;
    chats!.readReceiptDefault!().then((value) => active && setOn(value), (error) => active && setStatus(friendlyError(error, "Couldn’t load this setting.")));
    return () => { active = false; };
  }, [live]);
  if (!live) return null;

  async function change(next: boolean) {
    setStatus("");
    const before = on;
    setOn(next);
    try {
      await chats!.setReadReceipts!("default", undefined, next);
      setStatus("Saved.");
    } catch (error) {
      setOn(before);
      setStatus(friendlyError(error, "Couldn’t save the setting."));
    }
  }
  return (
    <div className="message-request-settings" role="group" aria-labelledby="read-receipt-settings-title" data-component="ReadReceiptSettings">
      <h3 id="read-receipt-settings-title">Read receipts</h3>
      <label className="toggle-row">
        <input type="checkbox" checked={on ?? false} disabled={on === null} onChange={(event) => void change(event.currentTarget.checked)} data-testid="read-receipts-default" />
        <span>Show when I’ve read messages</span>
      </label>
      <p className="note">
        Off by default. In a one-to-one chat they show only when you both have them on: turn them off and you
        won’t see others’ either. Each chat can have its own choice in its info; groups have one setting for
        everyone. “Delivered” always shows. Receipts are end-to-end encrypted.
      </p>
      <p className="status" role="status">{status}</p>
    </div>
  );
}
