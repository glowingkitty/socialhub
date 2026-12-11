/**
 * Where you met someone, shown in Chats to help remember who they are (Marco, 30 Nov 2026;
 * docs/specs/chat-where-met.md): the chat list ("Dave · X-Sign") and the open chat's header
 * ("Met at X-Sign · View profile"), and Chats search matches it.
 *
 * It is your own private note about the contact: read on this device only, from the private record
 * linked to their profile (the end-to-end encrypted contact from the connect flow, or edited later)
 * or, in the demo, the person's meeting place. It is never sent anywhere by this code and never
 * shown to the other person. One-to-one chats only: groups never show a member's place.
 * Apple: SocialHubKit `ChatMet`.
 */
import { meetingDetail } from "./meeting-date";
import { demo } from "./demo";
import { isGroup } from "./group-chats";
import { privateRecordFor } from "./private-messengers";
import { relationOf } from "./circle-order";
import type { Conversation } from "./types";
import { t } from "./i18n";

/** The venue's name, else its city; trimmed, nothing when neither is saved. */
export function metLabel(place: { name?: string; city?: string } | null | undefined): string | null {
  return place?.name?.trim() || place?.city?.trim() || null;
}

/** Where you met the person of a one-to-one chat, or null (groups, nothing saved). */
function chatMeetingPlace(chat: Conversation) {
  if (isGroup(chat) || chat.personIds.length !== 1) return null;
  const id = chat.personIds[0];
  const record = privateRecordFor(id, demo.contacts);
  if (record?.meetingPlace) return record.meetingPlace;
  const person = demo.people.find((p) => p.id === id);
  return person && relationOf(person) !== "other" ? person.meetingPlace : null;
}

export function chatMetAt(chat: Conversation): string | null {
  return metLabel(chatMeetingPlace(chat));
}

export function chatMeetingLine(chat: Conversation): string | null {
  const place = chatMeetingPlace(chat);
  const label = metLabel(place);
  if (!label) return null;
  const date = place?.date;
  const when = date && date.length > 10 ? meetingDetail(date) : "";
  return when ? t("chats.youMetAtWhen", { place: label, when }) : t("chats.youMetAt", { place: label });
}
