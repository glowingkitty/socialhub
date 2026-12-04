/**
 * The composer of a request chat (lib/request-chats.ts, docs/specs/message-requests.md): the
 * regular MessageComposer, text only, whose first message is sent as the message request. Once
 * it is sent, a short line takes the composer's place until they accept. Native:
 * RequestComposer in ChatScreen.swift.
 */
import { notify } from "#lib/demo";
import { MESSAGE_REQUEST_CHARS, messageRequestError, sendRequestChat } from "#lib/request-chats";
import type { Conversation } from "#lib/types";
import MessageComposer from "./MessageComposer";
import "./RequestComposer.css";

const firstName = (name: string) => name.trim().split(/\s+/)[0] || name;

export default function RequestComposer({ chat }: { chat: Conversation }) {
  const first = firstName(chat.title);
  if (chat.request?.state === "pending") {
    return (
      <p className="request-composer-note waiting" role="status" data-testid="request-chat-waiting" data-component="RequestComposer">
        Request sent · waiting for {first}. You can write more once they accept.
      </p>
    );
  }
  return (
    <div className="request-composer" data-component="RequestComposer">
      <p className="request-composer-note" data-testid="request-chat-hint" data-component="RequestComposer">
        {first} hasn’t met you yet: your first message goes as a request (text only, up to {MESSAGE_REQUEST_CHARS} characters).
      </p>
      <MessageComposer
        onSend={(text) => sendRequestChat(chat, text).catch((error: Error) => {
          notify(messageRequestError(error.message));
          throw error;
        })}
        attachLockedReason="Message requests are text only"
      />
    </div>
  );
}
