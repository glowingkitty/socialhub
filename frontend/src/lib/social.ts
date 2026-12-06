/**
 * Live connection state of the real build: pending requests (People row and tab badge),
 * end-to-end exchanged usernames, and the in-app banners for new requests, accepted
 * connections and new chat messages. All protocol work happens in the Rust core; this only
 * polls it while the page is visible and turns changes into presentation state.
 */
import { observable } from "./store";
import { pushBanner } from "./notifications";
import { sectionHref } from "./navigation";
import { panels } from "./panels";

export interface PendingRequest {
  id: string;
  /** "acct:<id>" of the other person. */
  personId: string;
  name: string;
  avatar: string;
  /** The private photo they sent with the request (data URL), if any. */
  photo?: string;
  /** How they asked: `qr` (scanned in person), `link` (your invite link), or a direct request. */
  via?: string;
}

/**
 * A message request (docs/specs/message-requests.md): a first message from someone who hasn't
 * met you (incoming) or that you sent (outgoing). The text was opened on this device.
 */
export interface MessageRequest {
  id: string;
  /** "acct:<id>" of the other person. */
  personId: string;
  name: string;
  username: string;
  city: string | null;
  avatar: string;
  text: string | null;
  /** Outgoing requests show a silent decline as pending. */
  state: "pending" | "accepted" | "declined";
  chatId: string | null;
}

/** Called after the sent message requests change (request-chats.ts keeps Chats in step). */
let outgoingChanged: (() => void) | null = null;
export function onMessageOutgoing(listener: () => void) { outgoingChanged = listener; }

export const social = observable({
  /** Message requests waiting for you, and the ones you sent. */
  messageIncoming: [] as MessageRequest[],
  messageOutgoing: [] as MessageRequest[],
  /** Accepted requests' chats → the other person's public name (sent or received). */
  messageChatNames: {} as Record<string, { personId: string; name: string }>,
  incoming: [] as PendingRequest[],
  outgoing: [] as PendingRequest[],
  direct: [] as PendingRequest[],
  /** Account/device id → username received end-to-end encrypted from that person. */
  names: {} as Record<string, string>,
  /** Last seen sequence per chat, to notice new messages. */
  sequences: {} as Record<string, number>,
  ready: false,
});

export interface SocialSource {
  requests(): Promise<{ incoming: PendingRequest[]; outgoing: PendingRequest[]; direct?: PendingRequest[] }>;
  names(): Promise<Record<string, string>>;
  chats(): Promise<{ id: string; sequence: number }[]>;
  /** Newest message of a chat (sender name, text, own?) for the banner. */
  latest(chatId: string): Promise<{ sender: string; text: string; own: boolean; avatar?: string } | null>;
  connected(personId: string): boolean;
  /** Accounts only. */
  messageRequests?(): Promise<{ incoming: MessageRequest[]; outgoing: MessageRequest[] }>;
}

export const POLL_MS = Number(import.meta.env?.VITE_SOCIALHUB_SOCIAL_MS) || 3000;

let timer: ReturnType<typeof setInterval> | undefined;
let running = false;
let source: SocialSource | null = null;

/** Display name for a request or person: the E2E username, else a short neutral label. */
export function displayName(id: string, fallback?: string | null) {
  return social.names[id] || fallback || `Someone ${id.slice(0, 4)}`;
}

function currentChat() {
  const panel = panels.selected;
  return panel?.kind === "chat" ? panel.id : null;
}

export async function pollSocial() {
  if (!source || running) return;
  running = true;
  try {
    const names = await source.names().catch(() => social.names);
    social.names = names;
    const { incoming, outgoing, direct = [] } = await source.requests();
    if (social.ready) {
      const known = new Set(social.incoming.map(({ id }) => id));
      for (const request of incoming) {
        if (!known.has(request.id))
          pushBanner({
            id: `request-${request.id}`, kind: "request", title: `${request.name} says you’ve met`, body: "Tap to see the request in People",
            avatar: request.avatar, href: sectionHref("people", { preservePanel: false, query: { requests: "1" } }),
          });
      }
      const seen = new Set(social.direct.map(({ id }) => id));
      for (const connection of direct) {
        if (!seen.has(connection.id)) pushBanner({
          id: `connected-${connection.id}`, kind: "accepted", title: `${connection.name} connected with you`,
          body: "You can chat now", avatar: connection.avatar,
          href: sectionHref("people", { preservePanel: false, query: { panel: `profile:${connection.personId}` } }),
        });
      }
      const stillOutgoing = new Set(outgoing.map(({ id }) => id));
      for (const request of social.outgoing) {
        if (!stillOutgoing.has(request.id) && source.connected(request.personId))
          pushBanner({
            id: `accepted-${request.id}`, kind: "accepted", title: `${displayName(request.personId.replace(/^acct:/, ""), request.name)} accepted your request`,
            body: "You can chat now", avatar: request.avatar,
            href: sectionHref("people", { preservePanel: false, query: { panel: `profile:${request.personId}` } }),
          });
      }
    }
    social.incoming = incoming;
    social.outgoing = outgoing;
    social.direct = direct;
    const messages = await source.messageRequests?.().catch(() => null);
    if (messages) {
      const pendingIn = messages.incoming.filter(({ state }) => state === "pending");
      if (social.ready) {
        const known = new Set(social.messageIncoming.map(({ id }) => id));
        for (const request of pendingIn) {
          if (!known.has(request.id))
            pushBanner({
              id: `message-request-${request.id}`, kind: "message-request", title: `${request.name} wants to message you`,
              body: "Tap to read their first message in People", avatar: request.avatar,
              href: sectionHref("people", { preservePanel: false, query: { requests: "1" } }),
            });
        }
      }
      for (const request of [...messages.incoming, ...messages.outgoing]) {
        if (request.chatId && request.name && social.messageChatNames[request.chatId]?.name !== request.name)
          social.messageChatNames[request.chatId] = { personId: request.personId, name: request.name };
      }
      social.messageIncoming = pendingIn;
      social.messageOutgoing = messages.outgoing;
      outgoingChanged?.();
    }
    const chats = await source.chats().catch(() => null);
    if (chats) {
      const open = currentChat();
      for (const { id, sequence } of chats) {
        const before = social.sequences[id];
        social.sequences[id] = sequence;
        // A chat first seen after the initial poll is new: its first message is news too.
        if (!social.ready || (before !== undefined && sequence <= before) || id === open) continue;
        const latest = await source.latest(id).catch(() => null);
        if (latest && !latest.own)
          pushBanner({
            id: `message-${id}-${sequence}`, kind: "message", title: latest.sender, body: latest.text || "Sent a message",
            avatar: latest.avatar ?? "",
            href: sectionHref("chats", { preservePanel: false, query: { panel: `chat:${id}` } }),
          });
      }
    }
    social.ready = true;
  } catch {
    /* Offline or signed out: try again on the next tick. */
  } finally {
    running = false;
  }
}

export function startSocial(next: SocialSource) {
  source = next;
  stopSocial(false);
  void pollSocial();
  timer = setInterval(() => {
    if (document.visibilityState === "visible") void pollSocial();
  }, POLL_MS);
  document.addEventListener("visibilitychange", onVisible);
  navigator.serviceWorker?.addEventListener("message", onWorkerMessage);
}
/** The service worker relays request pushes (look now) and clicks on their notification. */
const onWorkerMessage = (event: MessageEvent) => {
  // A message push while SocialHub is visible: the poll shows its banner (not for the open chat).
  if (event.data?.type === "socialhub-request" || event.data?.type === "socialhub-message") void pollSocial();
  if (event.data?.type === "socialhub-open-people") window.location.hash = "people";
};
export function stopSocial(reset = true) {
  if (timer) clearInterval(timer);
  timer = undefined;
  document.removeEventListener("visibilitychange", onVisible);
  navigator.serviceWorker?.removeEventListener("message", onWorkerMessage);
  if (reset) {
    source = null;
    social.incoming = [];
    social.outgoing = [];
    social.direct = [];
    social.messageIncoming = [];
    social.messageOutgoing = [];
    social.messageChatNames = {};
    social.names = {};
    social.sequences = {};
    social.ready = false;
  }
}
const onVisible = () => {
  if (document.visibilityState === "visible") void pollSocial();
};
