/**
 * The composer of a request chat (lib/request-chats.ts, docs/specs/message-requests.md): the
 * regular MessageComposer, text only, whose first message is sent as the message request. Once
 * it is sent, a short line takes the composer's place until they accept. Native:
 * RequestComposer in ChatScreen.swift.
 */
import { notify } from "#lib/demo";
import { lockdownNotice } from "#lib/lockdown";
import { MESSAGE_REQUEST_CHARS, messageRequestError, sendRequestChat } from "#lib/request-chats";
import type { Conversation } from "#lib/types";
import { upgradeFromError } from "#lib/upgrade";
import MessageComposer, { type MessageDraft } from "./MessageComposer";
import "./RequestComposer.css";
import { t } from "#lib/i18n";

const firstName = (name: string) => name.trim().split(/\s+/)[0] || name;

export default function RequestComposer({ chat, draft }: { chat: Conversation; draft?: MessageDraft }) {
  const first = firstName(chat.title);
  if (chat.request?.state === "pending") {
    return (
      <p className="request-composer-note waiting" role="status" data-testid="request-chat-waiting" data-component="RequestComposer">
        {t("requests.composerWaiting", { name: first })}
      </p>
    );
  }
  return (
    <div className="request-composer" data-component="RequestComposer">
      <p className="request-composer-note" data-testid="request-chat-hint" data-component="RequestComposer">
        {t("requests.composerHint", { name: first, count: MESSAGE_REQUEST_CHARS })}
      </p>
      <MessageComposer
        draft={draft}
        onSend={(text) => sendRequestChat(chat, text).catch((error: Error) => {
          // No plan: the upgrade sheet opens; the text stays in the field.
          // The core refuses in lockdown and sends nothing (docs/specs/lockdown.md LD-24).
          if (/lockdown_message_request/.test(error.message)) lockdownNotice.reason = "request";
          else if (!upgradeFromError(error, "message")) notify(messageRequestError(error.message));
          throw error;
        })}
        attachLockedReason={t("requests.composerTextOnly")}
      />
    </div>
  );
}
