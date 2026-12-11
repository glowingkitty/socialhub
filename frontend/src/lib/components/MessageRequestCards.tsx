/**
 * "Wants to message you" at the top of People (docs/specs/message-requests.md): message
 * requests from people you haven't met, one card at a time, above and apart from "These people
 * say you've met". Same card and gestures (accept right, decline left, buttons outside the card,
 * arrow keys), with their first message under the card and Report and Block below it.
 * Accepting opens a normal end-to-end encrypted chat that starts with their message; it does
 * not make you "met". Declining is silent; Settings lists it with undo. Native:
 * MessageRequestCards.swift.
 */
import { useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { blockPerson } from "#lib/blocks";
import { acceptDemoMessageRequest, declineDemoMessageRequest, demoMessageRequests } from "#lib/demo-message-requests";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import { social, type MessageRequest } from "#lib/social";
import { useStore } from "#lib/store";
import ReportDialog from "./ReportDialog";
import RequestCards, { type RequestCardsCopy } from "./RequestCards";
import { t, useLanguage } from "#lib/i18n";

/** The card copy; the getters read the current language when the cards render. */
export const MESSAGE_COPY: RequestCardsCopy = {
  id: "message-request-card",
  get title() { return t("chats.reqTitle"); },
  get roleDescription() { return t("chats.reqRole"); },
  detail: (request) => {
    const city = (request as unknown as MessageRequest).city;
    return city ? t("chats.reqDetailCity", { city }) : t("chats.messageRequest");
  },
  label: (request) => t("chats.reqLabel", { name: request.name }),
  get accept() { return t("chats.reqReply"); },
  acceptLabel: (request) => t("chats.reqAcceptLabel", { name: request.name }),
  rejectLabel: (request) => t("chats.reqDeclineLabel", { name: request.name }),
  get rejectTitle() { return t("chats.reqDeclineTitle"); },
  get rejectStamp() { return t("chats.reqDecline"); },
  accepted: (request) => t("chats.reqAccepted", { name: request.name }),
  rejected: (request) => t("chats.reqDeclined", { name: request.name }),
};

interface Props {
  /** Previews and tests: these requests and actions instead of the app's. */
  requests?: MessageRequest[];
  onAccept?: (request: MessageRequest) => Promise<string | void>;
  onDecline?: (request: MessageRequest) => Promise<void>;
}

export default function MessageRequestCards({ requests: given, onAccept, onDecline }: Props) {
  useStore();
  useLanguage();
  const [reporting, setReporting] = useState<MessageRequest | null>(null);
  const [blockAsk, setBlockAsk] = useState<{ request: MessageRequest; hide: () => void } | null>(null);
  const [status, setStatus] = useState("");
  /** The card stack says this itself while cards are left. */
  const [declined, setDeclined] = useState("");
  const requests = given ?? (REAL_BACKEND ? social.messageIncoming : demoMessageRequests());
  const api = backend().messageRequests;

  async function accept(request: MessageRequest) {
    const chatId = onAccept ? await onAccept(request) : api ? await api.accept(request.id) : acceptDemoMessageRequest(request.id);
    if (chatId && !given) void goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${chatId}` } }));
  }
  async function decline(request: MessageRequest) {
    if (onDecline) await onDecline(request);
    else if (api) await api.decline(request.id);
    else declineDemoMessageRequest(request.id);
    // The stack goes once the last request is declined: the status stays here.
    setDeclined(MESSAGE_COPY.rejected(request));
  }
  async function block(request: MessageRequest, hide: () => void) {
    await backend().block?.(request.personId);
    blockPerson(request.personId);
    if (api) await api.decline(request.id).catch(() => {});
    else declineDemoMessageRequest(request.id);
    hide();
    setStatus(t("chats.reqBlocked", { name: request.name }));
    setBlockAsk(null);
  }

  if (!requests.length && !status && !declined) return null;
  return (
    <div className="message-request-cards" data-component="MessageRequestCards">
      {requests.length ? (
        <RequestCards<MessageRequest>
          requests={requests}
          copy={MESSAGE_COPY}
          onAccept={async (request) => { await accept(request); }}
          onReject={decline}
          body={(request) => (
            <blockquote className="message-request-text" data-testid="message-request-text" data-component="MessageRequestCards">
              {request.text ?? t("chats.reqUnreadable")}
            </blockquote>
          )}
          footer={(request, hide) => (
            <div className="message-request-tools" data-component="MessageRequestCards">
              <button type="button" className="text-button" onClick={() => setReporting(request)}>{t("chats.report")}</button>
              <button type="button" className="text-button" onClick={() => setBlockAsk({ request, hide })}>{t("chats.block")}</button>
            </div>
          )}
        />
      ) : null}
      {blockAsk ? (
        <div className="message-request-confirm" role="group" aria-label={t("chats.blockTitle", { name: blockAsk.request.name })} data-component="MessageRequestCards">
          <p>{t("chats.reqBlockBody", { name: blockAsk.request.name })}</p>
          <div>
            <button type="button" className="button" onClick={() => setBlockAsk(null)}>{t("common.cancel")}</button>
            <button type="button" className="button primary" onClick={() => void block(blockAsk.request, blockAsk.hide)}>{t("chats.block")}</button>
          </div>
        </div>
      ) : null}
      {status || (declined && !requests.length) ? <p className="request-status" role="status">{status || declined}</p> : null}
      {reporting ? (
        <ReportDialog kind="message_request" encrypted onClose={() => setReporting(null)} onSend={async (reason, note) => {
          await backend().posts?.report?.({ kind: "message_request", id: reporting.id, reason, note, text: reporting.text ?? "" });
          setStatus(t("chats.reportThanks"));
        }} />
      ) : null}
    </div>
  );
}
