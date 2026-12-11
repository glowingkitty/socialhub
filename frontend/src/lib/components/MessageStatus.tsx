import { t, useLanguage } from "#lib/i18n";
import "./MessageStatus.css";

/** Where an own message is (docs/specs/chat-sending.md, chat-receipts.md). */
export type MessageState = "sending" | "failed" | "sent";

interface Props {
  state: MessageState;
  /** Why it failed (a short reason under the retry), if known. */
  reason?: string;
  onRetry?: () => void;
  /** Sent messages: "Sent", "Delivered", "Read by 2 of 4" or "Read" (lib/chat-receipts.ts). */
  label?: string;
}

/**
 * The small line under the sender's own bubble: "Sending…" from the tap, "Sent" once the server
 * has it (under the newest own message only), then "Delivered" and "Read" (receipts), or "Not sent · Retry". Apple `MessageStatusLine`.
 */
export default function MessageStatus({ state, reason, onRetry, label }: Props) {
  useLanguage();
  if (state === "failed") {
    return (
      <p className="message-status failed" role="status" data-component="MessageStatus">
        <button type="button" onClick={onRetry} data-component="MessageStatus">{t("chats.notSentRetry")}</button>
        {reason ? <small data-component="MessageStatus">{reason}</small> : null}
      </p>
    );
  }
  return (
    <p className={`message-status ${state}`} data-component="MessageStatus">
      {state === "sending" ? t("chats.sending") : label ?? t("chats.statusSent")}
    </p>
  );
}
