/**
 * Message requests in the regular chat UI (docs/specs/message-requests.md, owner correction
 * 4 Dec 2026). Messaging someone you haven't met opens a normal chat with them in Chats; the
 * first message you send there is the request (sealed to them end to end by the core, as
 * before). Until they accept, that chat holds just your request with "Request sent · waiting for
 * …" in place of the composer. Once they accept, the real chat (which starts with the request)
 * replaces it. The recipient sees only the card in People until they accept.
 *
 * The chat is `request:<acct:id>`: built on this device from the requests you sent
 * (`social.messageOutgoing`), never sent to the server as a chat id. Native: RequestChats.swift.
 */
import { lockdownState } from "#lib/lockdown";
import { backend } from "./backend";
import { demo } from "./demo";
import { avatarSrc } from "./media";
import { openPanel, panels } from "./panels";
import { onMessageOutgoing, social, type MessageRequest } from "./social";
import { clearPictureReplyDraft, pictureReplyDrafts } from "./picture-reply";
import type { Conversation, Person } from "./types";
import { t } from "./i18n";

export const REQUEST_CHAT_PREFIX = "request:";
export const MESSAGE_REQUEST_CHARS = 500;

export const isRequestChat = (chat: Pick<Conversation, "id"> | null | undefined) =>
  !!chat?.id.startsWith(REQUEST_CHAT_PREFIX);
const chatIdFor = (personId: string) => REQUEST_CHAT_PREFIX + personId;

/** What the server and core refuse, in words. */
export function messageRequestError(message: string) {
  if (/message_requests_off/.test(message)) return t("chats.requestsOff");
  if (/rate_limited|429/.test(message)) return t("chats.requestsRateLimited");
  if (/message_request_waiting/.test(message)) return t("chats.requestsWaiting");
  if (/already_connected/.test(message)) return t("chats.requestsConnected");
  if (/plan_required/.test(message)) return t("chats.requestsPlan");
  if (/signup_required/.test(message)) return t("chats.requestsSignup");
  if (/too_long|invalid_text/.test(message)) return t("chats.requestsTooLong", { max: MESSAGE_REQUEST_CHARS });
  return t("chats.requestsSendError");
}

function requestMessage(request: MessageRequest) {
  return {
    id: `request-message:${request.id}`, authorId: "me", text: request.text ?? "", time: t("chats.statusSent"),
    messageRequest: true, ...(request.pictureReply ? { pictureReply: request.pictureReply } : {}),
  };
}

/**
 * The chat for writing to this person: the accepted request's real chat, the waiting request's
 * chat, or a new empty one (left out of the list until you send).
 */
export function requestChatFor(person: Person): string {
  const sent = social.messageOutgoing.find((request) => request.personId === person.id);
  if (sent?.state === "accepted" && sent.chatId) return sent.chatId;
  const id = chatIdFor(person.id);
  if (!demo.conversations.some((chat) => chat.id === id)) {
    demo.conversations = [{
      id, personIds: [person.id], title: person.name, unread: 0,
      messages: sent ? [requestMessage(sent)] : [],
      request: { personId: person.id, state: sent ? "pending" : "draft" },
    }, ...demo.conversations];
  }
  return id;
}

/**
 * Keep the request chats in step with the requests you sent: a waiting (or silently declined)
 * request shows as waiting; an accepted one hands over to its real chat.
 */
export function syncRequestChats() {
  const outgoing = new Map(social.messageOutgoing.map((request) => [request.personId, request]));
  let chats = demo.conversations;
  let changed = false;
  for (const request of social.messageOutgoing) {
    const id = chatIdFor(request.personId);
    const chat = chats.find((c) => c.id === id);
    if (request.state === "accepted") {
      // Hand over only once the real chat is on this device, so an open chat never points at nothing.
      if (!chat || !request.chatId || !chats.some((c) => c.id === request.chatId)) continue;
      chats = chats.filter((c) => c.id !== id);
      changed = true;
      const selected = panels.selected;
      if (request.chatId && selected?.kind === "chat" && selected.id === id) openPanel({ kind: "chat", id: request.chatId });
      continue;
    }
    if (chat?.request?.state === "pending" && chat.messages.length) continue;
    const person = demo.people.find((p) => p.id === request.personId);
    const next: Conversation = {
      id, personIds: [request.personId], title: person?.name ?? request.name, unread: 0,
      messages: [requestMessage(request)], request: { personId: request.personId, state: "pending" },
    };
    chats = chat ? chats.map((c) => (c.id === id ? next : c)) : [next, ...chats];
    changed = true;
  }
  // A draft for someone who has since taken back their request stays a draft; waiting chats
  // whose request is gone (account deleted) leave.
  const gone = chats.filter((c) => c.request?.state === "pending" && !outgoing.has(c.request.personId));
  if (gone.length) {
    chats = chats.filter((c) => !gone.includes(c));
    changed = true;
  }
  if (changed) demo.conversations = chats;
  // A chat that started as a request is named by their public name until you've met
  // (it may have arrived before the request list did).
  for (const [chatId, { personId, name }] of Object.entries(social.messageChatNames)) {
    const person = demo.people.find((p) => p.id === personId);
    if (person?.connected) continue;
    const chat = demo.conversations.find((c) => c.id === chatId);
    if (chat && !chat.group && chat.title !== name) chat.title = name;
    if (person && person.name !== name && !person.publicDirectory) person.name = name;
  }
}

/** Send the first message of a request chat as the message request. */
export async function sendRequestChat(chat: Conversation, text: string) {
  const personId = chat.request?.personId;
  if (!personId) return;
  const body = text.trim();
  if (!body) return;
  if ([...body].length > MESSAGE_REQUEST_CHARS) throw new Error("too_long");
  const api = backend().messageRequests;
  const person = demo.people.find((p) => p.id === personId);
  // A reply to their profile picture carries its reference (docs/specs/profile-picture-history.md).
  const draft = pictureReplyDrafts[chat.id];
  const pictureReply = draft ? { owner: draft.owner, picture: draft.picture } : undefined;
  let request: MessageRequest;
  if (api) {
    const sent = await api.send(personId, body, pictureReply);
    request = {
      id: sent.id, personId, name: person?.name ?? chat.title, username: person?.handle ?? "",
      city: person?.homeCity ?? null, avatar: person ? avatarSrc(person) : "", text: body, state: "pending", chatId: null,
      ...(pictureReply ? { pictureReply } : {}),
    };
  } else {
    if (lockdownState.on) throw new Error("lockdown_message_request");
    request = {
      id: `demo-sent-${personId}`, personId, name: person?.name ?? chat.title, username: person?.handle ?? "",
      city: person?.homeCity ?? null, avatar: person ? avatarSrc(person) : "", text: body, state: "pending", chatId: null,
      ...(pictureReply ? { pictureReply } : {}),
    };
  }
  clearPictureReplyDraft(chat.id);
  social.messageOutgoing = [...social.messageOutgoing.filter((r) => r.personId !== personId), request];
  syncRequestChats();
}

onMessageOutgoing(syncRequestChats);
