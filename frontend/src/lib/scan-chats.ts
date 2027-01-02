/**
 * Someone without a guest profile scanned a code (owner, 1 Jan 2027): they see the scanned profile
 * at once and can write at once. Only the first message asks who they are ("Introduce yourself"),
 * makes the connection with the scan's ticket, and then goes out in the real chat. Until then
 * nothing is sent, and the server knows nothing it didn't know from the scan itself.
 *
 * The chat is `request:<acct:id>` with `request.scan`, a chat on this device only. Who was scanned
 * lives in this tab, like the ticket (connect-claim.ts), and ends with it.
 */
import { backend } from "./backend";
import { releaseClaim } from "./connect-claim";
import { demo } from "./demo";
import { openPanel, panels } from "./panels";
import { REQUEST_CHAT_PREFIX } from "./request-chats";
import { requireLocalProfile } from "./local-profile";
import { social } from "./social";
import type { Conversation } from "./types";

type Scan = NonNullable<ReturnType<typeof backend>["connectionCodes"]>;
type Preview = Awaited<ReturnType<Scan["preview"]>>;
interface Scanned { personId: string; name: string; ticket: string; token: string; peer: Preview["peer"] }

const scanned = new Map<string, Scanned>();

export function rememberScan(preview: Preview, token: string) {
  const personId = `acct:${preview.peer.id}`;
  scanned.set(personId, { personId, name: preview.draft.name, ticket: preview.ticket, token, peer: preview.peer });
}
export const scanOf = (personId: string | undefined) => (personId ? scanned.get(personId) : undefined);

/** The chat for writing to someone just scanned; left out of the list until a message is sent. */
export function scanChatFor(personId: string): string | null {
  const scan = scanned.get(personId);
  if (!scan) return null;
  const id = REQUEST_CHAT_PREFIX + personId;
  if (!demo.conversations.some((chat) => chat.id === id)) demo.conversations = [{
    id, personIds: [personId], title: scan.name, unread: 0, messages: [], request: { personId, state: "draft", scan: true },
  }, ...demo.conversations];
  return id;
}

/** Introduce yourself (once) and connect; the real chat with them. */
async function connectScanned(personId: string | undefined, action: "send" | "call") {
  const scan = scanOf(personId);
  const { connectionCodes: codes, chats } = backend();
  if (!scan || !codes || !chats) throw new Error("connection_code_expired");
  await requireLocalProfile("connect", { name: scan.name, action });
  // The name from their code, until their encrypted card brings it.
  social.names[scan.peer.id] ??= scan.name;
  await codes.redeem(scan.ticket, scan.token, scan.peer);
  const id = await chats.create(scan.personId);
  scanned.delete(scan.personId);
  releaseClaim();
  return { id, chats };
}

/** Call before the first message: the same sheet, then the chat to call in. */
export const connectToCall = (personId: string) => connectScanned(personId, "call").then(({ id }) => id);

/** The first message: introduce yourself (once), connect, then send it in the real chat. */
export async function sendScanChat(chat: Conversation, text: string) {
  const body = text.trim();
  if (!body) return;
  // Connected already when only the message failed: then it goes to the chat there is.
  const personId = chat.request?.personId;
  const existing = demo.conversations.find((entry) => !entry.group && !entry.request && entry.personIds.length === 1 && entry.personIds[0] === personId);
  const { id, chats } = existing ? { id: existing.id, chats: backend().chats! } : await connectScanned(personId, "send");
  const open = panels.selected;
  await chats.send(id, body);
  if (open?.kind === "chat" && open.id === chat.id) openPanel({ kind: "chat", id });
  demo.conversations = demo.conversations.filter((entry) => entry.id !== chat.id);
}
