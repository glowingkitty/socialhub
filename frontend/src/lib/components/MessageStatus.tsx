import "./MessageStatus.css";

/** Where an own message is (docs/specs/chat-sending.md). "delivered"/"read" wait for receipts. */
export type MessageState = "sending" | "failed" | "sent";

interface Props {
  state: MessageState;
  /** Why it failed (a short reason under the retry), if known. */
  reason?: string;
  onRetry?: () => void;
}

/**
 * The small line under the sender's own bubble: "Sending…" from the tap, "Sent" once the server
 * has it (under the newest own message only), or "Not sent · Retry". Apple `MessageStatusLine`.
 */
export default function MessageStatus({ state, reason, onRetry }: Props) {
  if (state === "failed") {
    return (
      <p className="message-status failed" role="status" data-component="MessageStatus">
        <button type="button" onClick={onRetry} data-component="MessageStatus">Not sent · Retry</button>
        {reason ? <small data-component="MessageStatus">{reason}</small> : null}
      </p>
    );
  }
  return (
    <p className={`message-status ${state}`} data-component="MessageStatus">
      {state === "sending" ? "Sending…" : "Sent"}
    </p>
  );
}
