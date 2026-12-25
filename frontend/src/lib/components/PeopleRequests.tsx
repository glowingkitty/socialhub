/**
 * The request stack at the top of People (docs/specs/message-requests.md, docs/specs/invite-links.md):
 * message requests ("Wants to message you" + their first message) and connection requests
 * ("Says you've met" + where and when) share one stack, one card at a time with "1 of N".
 * Swipe right or ✓ accepts, swipe left or ✕ declines; Report and Block sit in the card's "…"
 * menu, and right after a decline the stack offers Block and Report once more for that person.
 * Accepting a message request opens a normal end-to-end encrypted chat that starts with their
 * message (it does not make you "met"); accepting "we've met" runs the connect. Declines are
 * silent; Settings lists them with undo. Native: PeopleRequestsView.swift.
 */
import { useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { blockPerson } from "#lib/blocks";
import { acceptDemoMessageRequest, declineDemoMessageRequest, demoMessageRequests } from "#lib/demo-message-requests";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import { social, type MessageRequest, type PendingRequest } from "#lib/social";
import { useStore } from "#lib/store";
import { formatRelative } from "#lib/i18n/format";
import type { ReportReason } from "#lib/backend/types";
import ReportDialog from "./ReportDialog";
import RequestCards, { MEET_COPY, type RequestCardsCopy } from "./RequestCards";
import { t, useLanguage } from "#lib/i18n";

/** The message request card's copy; the getters read the current language when the cards render. */
export const MESSAGE_COPY: RequestCardsCopy = {
  id: "message-request-card",
  icon: "mail",
  acceptIcon: "reply",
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

/** One card of the stack: a message request or a "says you've met" request. */
export type PeopleRequest =
  | (MessageRequest & { kind: "message" })
  | (PendingRequest & { kind: "meet" });

/** Message requests first (as before), then "says you've met", each in arrival order. */
export function peopleRequestStack(messages: MessageRequest[], meet: PendingRequest[]): PeopleRequest[] {
  return [
    ...messages.map((request) => ({ ...request, kind: "message" as const })),
    ...meet.map((request) => ({ ...request, kind: "meet" as const })),
  ];
}

/** "Met at Mauerpark · 2 days ago": where and when, from what the request carries. */
export function metWhereWhen(request: PendingRequest, now = Date.now()): string {
  return [request.place ? t("requests.metAt", { place: request.place }) : "", request.sentAt ? formatRelative(request.sentAt, now) : ""]
    .filter(Boolean).join(" · ");
}

interface Props {
  /** Message requests; omitted: the app's (none for guests: pass []). */
  messages?: MessageRequest[];
  /** "Says you've met" requests; null: not available in this build. */
  meet: PendingRequest[] | null;
  onAcceptMeet: (request: PendingRequest) => Promise<void>;
  onRejectMeet: (request: PendingRequest) => Promise<void>;
  /** Previews and tests: these actions instead of the app's. */
  onAcceptMessage?: (request: MessageRequest) => Promise<string | void>;
  onDeclineMessage?: (request: MessageRequest) => Promise<void>;
}

export default function PeopleRequests({ messages: given, meet, onAcceptMeet, onRejectMeet, onAcceptMessage, onDeclineMessage }: Props) {
  useStore();
  useLanguage();
  const [reporting, setReporting] = useState<PeopleRequest | null>(null);
  const [blockAsk, setBlockAsk] = useState<{ request: PeopleRequest; hide: () => void; declined: boolean } | null>(null);
  const [status, setStatus] = useState("");
  const messages = given ?? (REAL_BACKEND ? social.messageIncoming : demoMessageRequests());
  const requests = peopleRequestStack(messages, meet ?? []);
  const api = backend().messageRequests;

  async function accept(request: PeopleRequest) {
    setStatus("");
    if (request.kind === "meet") return onAcceptMeet(request);
    const chatId = onAcceptMessage ? await onAcceptMessage(request) : api ? await api.accept(request.id) : acceptDemoMessageRequest(request.id);
    if (chatId && !given) void goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${chatId}` } }));
  }
  async function decline(request: PeopleRequest) {
    setStatus("");
    setBlockAsk(null);
    if (request.kind === "meet") return onRejectMeet(request);
    if (onDeclineMessage) await onDeclineMessage(request);
    else if (api) await api.decline(request.id);
    else declineDemoMessageRequest(request.id);
  }
  /** Block: also declines the request when it is still on the stack (silent, like a decline). */
  async function block(request: PeopleRequest, hide: () => void, declined: boolean) {
    await backend().block?.(request.personId);
    blockPerson(request.personId);
    if (!declined) await decline(request).catch(() => {});
    hide();
    setStatus(t("chats.reqBlocked", { name: request.name }));
    setBlockAsk(null);
  }
  async function report(request: PeopleRequest, reason: ReportReason, note: string) {
    await sendReport(request, reason, note);
    setStatus(t("chats.reportThanks"));
  }

  // Always mounted (empty when nothing is pending), so the follow-up after the last decline stays.
  return (
    <div className="people-requests" data-component="PeopleRequests">
      <RequestCards<PeopleRequest>
        requests={requests}
        label={t("requests.stackLabel")}
        copy={(request) => (request.kind === "message" ? MESSAGE_COPY : MEET_COPY)}
        onAccept={accept}
        onReject={decline}
        body={(request) => request.kind === "message" ? (
          <blockquote className="message-request-text" data-testid="message-request-text" data-component="PeopleRequests">
            {request.text ?? t("chats.reqUnreadable")}
          </blockquote>
        ) : metWhereWhen(request) ? (
          <p className="request-met-where" data-testid="request-met-where" data-component="PeopleRequests">{metWhereWhen(request)}</p>
        ) : null}
        menu={(request, hide) => [
          { id: "report", icon: "report" as const, label: t("chats.report"), run: () => { setStatus(""); setReporting(request); } },
          { id: "block", icon: "block" as const, label: t("chats.block"), danger: true, run: () => { setStatus(""); setBlockAsk({ request, hide, declined: false }); } },
        ]}
        followUp={(request, done) => (
          <div className="request-follow-up" role="group" aria-label={t("requests.followUpLabel", { name: request.name })} data-testid="request-follow-up" data-component="PeopleRequests">
            <p role="status">{(request.kind === "message" ? MESSAGE_COPY : MEET_COPY).rejected(request)} {t("requests.followUpHint")}</p>
            <div>
              <button type="button" className="button outline" onClick={() => { done(); setReporting(request); }}>{t("chats.report")}</button>
              <button type="button" className="button outline" onClick={() => { done(); setBlockAsk({ request, hide: () => {}, declined: true }); }}>{t("chats.block")}</button>
            </div>
          </div>
        )}
      />
      {blockAsk ? (
        <div className="message-request-confirm" role="group" aria-label={t("chats.blockTitle", { name: blockAsk.request.name })} data-component="PeopleRequests">
          <p>{t("chats.reqBlockBody", { name: blockAsk.request.name })}</p>
          <div>
            <button type="button" className="button" onClick={() => setBlockAsk(null)}>{t("common.cancel")}</button>
            <button type="button" className="button primary" onClick={() => void block(blockAsk.request, blockAsk.hide, blockAsk.declined)}>{t("chats.block")}</button>
          </div>
        </div>
      ) : null}
      {status ? <p className="request-status" role="status" data-component="PeopleRequests">{status}</p> : null}
      {reporting ? (
        <ReportDialog kind={reporting.kind === "message" ? "message_request" : "profile"} encrypted={reporting.kind === "message"}
          onClose={() => setReporting(null)} onSend={(reason, note) => report(reporting, reason, note)} />
      ) : null}
    </div>
  );
}

/** A message request is reported with its text (sealed for the moderators); a meet request as the profile. */
async function sendReport(request: PeopleRequest, reason: ReportReason, note: string) {
  const send = backend().posts?.report;
  if (!send) return;
  if (request.kind === "message") await send({ kind: "message_request", id: request.id, reason, note, text: request.text ?? "" });
  else if (request.personId.startsWith("acct:")) await send({ kind: "profile", id: request.personId, reason, note });
}
