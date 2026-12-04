/**
 * Write a message request (docs/specs/message-requests.md): a short text-only first message to
 * someone you haven't met. It is end-to-end encrypted to them; they decide whether to reply.
 * One request per person. Native: MessageRequestSheet.swift.
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import "./MessageRequestSheet.css";

export const MESSAGE_REQUEST_CHARS = 500;
/** What the server and core refuse, in words. */
export function messageRequestError(message: string) {
  if (/message_requests_off/.test(message)) return "They don’t take message requests right now.";
  if (/rate_limited|429/.test(message)) return "You sent many message requests today. Try again tomorrow.";
  if (/message_request_waiting/.test(message)) return "They already sent you a request. Look in People.";
  if (/already_connected/.test(message)) return "You’re already connected. Open your chat instead.";
  if (/signup_required/.test(message)) return "Sign up to send message requests.";
  return "Couldn’t send it. Try again.";
}

interface Props {
  name: string;
  onSend: (text: string) => Promise<void>;
  onClose: () => void;
}

export default function MessageRequestSheet({ name, onSend, onClose }: Props) {
  const [text, setText] = useState("");
  const [sending, setSending] = useState(false);
  const [sent, setSent] = useState(false);
  const [error, setError] = useState("");
  const count = [...text.trim()].length;
  const tooLong = count > MESSAGE_REQUEST_CHARS;
  return (
    <Modal className="message-request-sheet" aria-labelledby="message-request-title" onClose={onClose} data-component="MessageRequestSheet">
      <form method="dialog" onSubmit={async (event) => {
        event.preventDefault();
        if (!count || tooLong || sending || sent) return;
        setSending(true);
        setError("");
        try {
          await onSend(text.trim());
          setSent(true);
        } catch (failure) {
          setError(messageRequestError(String((failure as Error)?.message ?? failure)));
        } finally {
          setSending(false);
        }
      }}>
        <h2 id="message-request-title">Message {name}</h2>
        {sent ? (
          <p role="status" data-testid="message-request-sent">Request sent. {name} will see your message and choose whether to reply.</p>
        ) : (
          <>
            <p className="message-request-help" id="message-request-help">They’ll see your first message and choose whether to reply. You can send one request.</p>
            <label>
              First message
              <textarea value={text} maxLength={MESSAGE_REQUEST_CHARS * 2} rows={4} autoFocus aria-describedby="message-request-help message-request-count"
                onChange={(event) => setText(event.target.value)} data-testid="message-request-input" />
            </label>
            <small id="message-request-count" className={tooLong ? "error" : undefined} aria-live="polite">{count}/{MESSAGE_REQUEST_CHARS}</small>
            {error ? <p className="error" role="alert">{error}</p> : null}
          </>
        )}
        <div className="message-request-actions">
          <button type="button" className="button" onClick={onClose}>{sent ? "Done" : "Cancel"}</button>
          {!sent ? <button type="submit" className="button primary" disabled={!count || tooLong || sending}>{sending ? "Sending…" : "Send request"}</button> : null}
        </div>
      </form>
    </Modal>
  );
}
