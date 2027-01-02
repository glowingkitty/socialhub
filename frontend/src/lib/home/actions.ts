/** What Home's buttons do: the app's own chats, calls, check-ins and sign-ups, nothing of its own. */
import { backend } from "../backend";
import { friendlyError } from "../backend/errors";
import { startCall, type CallMedia } from "../calls/state";
import { demo, notify, saveDemo, startChat } from "../demo";
import { itemError, needsApproval, needsSignupForm } from "../gatherings";
import { t } from "../i18n";
import { applyJoined } from "../join-state";
import { sectionHref } from "../navigation";
import { openPanel, switchTab } from "../panels";
import { goto } from "../router";
import type { EventItem, Person, Section } from "../types";

async function chatWith(person: Person): Promise<string> {
  const chat = demo.conversations.find((c) => !c.group && c.personIds.length === 1 && c.personIds[0] === person.id);
  if (chat) return chat.id;
  const chats = backend().chats;
  if (chats) return chats.create(person.id);
  startChat(person);
  return demo.selectedChat;
}
export function message(person: Person) {
  void chatWith(person).then((id) => openPanel({ kind: "chat", id }), (error) => notify(friendlyError(error)));
}
export function call(person: Person, media: CallMedia) {
  void chatWith(person).then((id) => startCall(id, media), (error) => notify(friendlyError(error)));
}

/** Joins at once; an event that asks something first opens. */
export async function join(event: EventItem, guest: boolean) {
  // As on Events: joining needs an account until guests can join too.
  if (guest) return notify(t("events.joinNeedsAccount"));
  if (needsSignupForm(event) || needsApproval(event)) return openPanel({ kind: "event", id: event.id });
  const api = backend().events;
  try {
    if (event.listingSource && api?.join) await api.join(event.id, true);
    else if (event.listingSource) applyJoined([...(demo.joinedListings ?? []).filter((id) => id !== event.id), event.id]);
    else if (api) await api.rsvp(event.id, "going");
    if (!api) { event.going = true; saveDemo(); }
    notify(t("events.rsvpNoticeGoing"));
  } catch (error) {
    notify(itemError(error));
  }
}

export const showCode = () => openPanel({ kind: "share" });
export const bringPeople = () => void goto(sectionHref("add_contact", { preservePanel: false }));
export const openSection = (section: Section, palette: string) =>
  switchTab(section, palette, window.matchMedia("(min-width: 900px)").matches, () => {});
