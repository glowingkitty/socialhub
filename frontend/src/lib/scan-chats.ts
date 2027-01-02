/**
 * Someone without a guest profile scanned a code (owner, 1 Jan 2027): they see the scanned profile
 * at once and can write at once. Only the first message asks who they are ("Introduce yourself"),
 * makes the connection with the scan's ticket, and then goes out in the real chat. Until then
 * nothing is sent, and the server knows nothing it didn't know from the scan itself.
 *
 * The chat is `request:<acct:id>` with `request.scan`, a chat on this device only. The ticket
 * lives in this tab (connect-claim.ts); who was scanned and what was written but not sent are kept
 * encrypted on this device. Without the ticket, sending asks to scan again, and the text stays.
 */
import { backend } from "./backend";
import { parseConnectionQr } from "./connection-qr";
import { heldLink, heldPeer, releaseClaim } from "./connect-claim";
import { demo } from "./demo";
import { openPanel, panels } from "./panels";
import { REQUEST_CHAT_PREFIX } from "./request-chats";
import { requireLocalProfile } from "./local-profile";
import { privatePrefs } from "./secure-store";
import { social } from "./social";
import { observable } from "./store";
import type { Conversation, LinkPreview, SavedContact } from "./types";

type Scan = NonNullable<ReturnType<typeof backend>["connectionCodes"]>;
type Preview = Awaited<ReturnType<Scan["preview"]>>;
interface Scanned { personId: string; name: string; ticket: string; token: string; peer: Preview["peer"] }

const scanned = new Map<string, Scanned>();

/** Encrypted on this device only (secure-store.ts), until connected or for a month. */
const STORAGE = "socialhub-scanned-v1";
const KEPT_MS = 30 * 86_400_000;
type Waiting = Record<string, { name: string; text: string; at: number }>;
/** Scanned and not connected yet: their name and the text not sent. */
const waiting = observable({ people: readWaiting() });
function readWaiting(): Waiting {
  try {
    const saved = JSON.parse(privatePrefs.get(STORAGE) ?? "{}") as Waiting;
    return Object.fromEntries(Object.entries(saved).filter(([, { at }]) => Date.now() - at < KEPT_MS));
  } catch { return {}; }
}
function keepWaiting() {
  if (Object.keys(waiting.people).length) privatePrefs.set(STORAGE, JSON.stringify(waiting.people));
  else privatePrefs.remove(STORAGE);
}
/** The account id of a saved contact who was just scanned and isn't connected yet. */
export const scannedPeerOf = (contact: SavedContact | undefined) => contact?.accounts?.map(({ raw }) => raw).find((raw) => raw in waiting.people && !demo.people.some(({ id, connected }) => id === raw && connected));
export const waitsFor = (accountId: string | null) => !!accountId && `acct:${accountId}` in waiting.people;
export const unsentTo = (personId: string) => !!waiting.people[personId]?.text.trim();
/** The draft of a chat with someone just scanned, kept over a reload. */
export const scanDraft = (personId: string) => ({
  get text() { return waiting.people[personId]?.text ?? ""; },
  set text(text: string) {
    if (!waiting.people[personId]) return;
    waiting.people[personId].text = text;
    keepWaiting();
  },
  mentions: [],
});

export function rememberScan(preview: Preview, token: string) {
  const personId = `acct:${preview.peer.id}`;
  scanned.set(personId, { personId, name: preview.draft.name, ticket: preview.ticket, token, peer: preview.peer });
  waiting.people[personId] = { name: preview.draft.name, text: waiting.people[personId]?.text ?? "", at: Date.now() };
  keepWaiting();
}
const scanOf = (personId: string | undefined) => (personId ? scanned.get(personId) : undefined);

/** The chat for writing to someone just scanned; left out of the list until a message is sent. */
export function scanChatFor(personId: string): string | null {
  const person = waiting.people[personId];
  if (!person) return null;
  const id = REQUEST_CHAT_PREFIX + personId;
  if (!demo.conversations.some((chat) => chat.id === id)) demo.conversations = [{
    id, personIds: [personId], title: person.name, unread: 0, messages: [], request: { personId, state: "draft", scan: true },
  }, ...demo.conversations];
  return id;
}

/** After a reload in such a chat: the same chat again, with its text. */
export const reopenScanChat = (chatId: string) => chatId.startsWith(REQUEST_CHAT_PREFIX) && scanChatFor(chatId.slice(REQUEST_CHAT_PREFIX.length));

/** The ticket this tab still holds for them, also after a reload. */
async function ticketFor(personId: string | undefined) {
  const known = scanOf(personId);
  if (known || !personId || `acct:${heldPeer()}` !== personId) return known;
  const code = parseConnectionQr(`${location.origin}/connect${heldLink()}`);
  const codes = backend().connectionCodes;
  if (!code || !codes) return undefined;
  rememberScan(await codes.preview(code), code.token);
  return scanOf(personId);
}

/** Introduce yourself (once) and connect; the real chat with them. */
async function connectScanned(personId: string | undefined, action: "send" | "call") {
  const scan = await ticketFor(personId);
  const { connectionCodes: codes, chats } = backend();
  if (!scan || !codes || !chats) throw new Error("connection_code_expired");
  await requireLocalProfile("connect", { to: { name: scan.name, action } });
  // The name from their code, until their encrypted card brings it.
  social.names[scan.peer.id] ??= scan.name;
  await codes.redeem(scan.ticket, scan.token, scan.peer);
  const id = await chats.create(scan.personId);
  scanned.delete(scan.personId);
  delete waiting.people[scan.personId];
  keepWaiting();
  releaseClaim();
  return { id, chats };
}

/** Call before the first message: the same sheet, then the chat to call in. */
export const connectToCall = (personId: string) => connectScanned(personId, "call").then(({ id }) => id);

/** The first message: introduce yourself (once), connect, then send it in the real chat. */
export async function sendScanChat(chat: Conversation, text: string, preview?: LinkPreview) {
  const body = text.trim();
  if (!body) return;
  // Connected already when only the message failed: then it goes to the chat there is.
  const personId = chat.request?.personId;
  const existing = demo.conversations.find((entry) => !entry.group && !entry.request && entry.personIds.length === 1 && entry.personIds[0] === personId);
  const { id, chats } = existing ? { id: existing.id, chats: backend().chats! } : await connectScanned(personId, "send");
  const open = panels.selected;
  await chats.send(id, body, undefined, undefined, preview);
  if (open?.kind === "chat" && open.id === chat.id) openPanel({ kind: "chat", id });
  demo.conversations = demo.conversations.filter((entry) => entry.id !== chat.id);
}
