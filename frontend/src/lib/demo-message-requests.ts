/**
 * The demo's message requests (fixtures build, docs/specs/message-requests.md): a fixture
 * person you haven't met wrote a first message. Accepting opens a chat with it as the first
 * message (it does not make you "met"); declining is silent and listed under Settings with
 * undo. Nothing leaves the browser.
 */
import { demo, saveDemo, startChat } from "./demo";
import { avatarSrc } from "./media";
import type { MessageRequest } from "./social";

export const DEMO_MESSAGE_REQUESTS: Record<string, string> = {
  jonas: "Hi! Our Sunday canal loop passes your street. Want to join us this week?",
};
const PREFIX = "demo-message-request-";
const personOf = (requestId: string) => requestId.slice(PREFIX.length);

function view(id: string): MessageRequest | null {
  const person = demo.people.find((entry) => entry.id === id);
  if (!person) return null;
  return {
    id: PREFIX + id, personId: id, name: person.name, username: person.handle, city: person.homeCity || person.location || null,
    avatar: avatarSrc(person), text: DEMO_MESSAGE_REQUESTS[id], state: demo.messageRequestsDone?.[id] ?? "pending", chatId: null,
  };
}
const all = () => Object.keys(DEMO_MESSAGE_REQUESTS).map(view).filter((request): request is MessageRequest => !!request);

export const demoMessageRequests = () => all().filter(({ state }) => state === "pending");
export const demoDeclinedMessageRequests = () => all().filter(({ state }) => state === "declined");

function settle(requestId: string, state: "accepted" | "declined" | null) {
  const done = { ...(demo.messageRequestsDone ?? {}) };
  if (state) done[personOf(requestId)] = state;
  else delete done[personOf(requestId)];
  demo.messageRequestsDone = done;
  saveDemo();
}
export function acceptDemoMessageRequest(requestId: string) {
  const id = personOf(requestId);
  const person = demo.people.find((entry) => entry.id === id);
  settle(requestId, "accepted");
  if (!person) return id;
  const own = (c: (typeof demo.conversations)[number]) => !c.group && c.personIds.length === 1 && c.personIds[0] === id;
  const existed = demo.conversations.some(own);
  startChat(person);
  const chat = demo.conversations.find(own);
  // Not met: they can write, but not call (lib/calls/met.ts).
  if (chat && !existed) chat.met = false;
  if (chat && !chat.messages.some((message) => message.id === `request-${id}`))
    chat.messages.unshift({ id: `request-${id}`, authorId: id, text: DEMO_MESSAGE_REQUESTS[id], time: "", messageRequest: true });
  saveDemo();
  return chat?.id ?? id;
}
export const declineDemoMessageRequest = (requestId: string) => settle(requestId, "declined");
export const restoreDemoMessageRequest = (requestId: string) => settle(requestId, null);
