/**
 * What the line under the sender's newest message says (docs/specs/chat-receipts.md; Apple
 * ChatReceiptsLogic.swift): Sent → Delivered → Read. One-to-one: Delivered once the other
 * person's device has it, Read once they read it (only while read receipts are on for both).
 * Groups: Delivered once every member has it, "Read by 2 of 4", then Read.
 */
import type { Conversation, Message } from "./types";

export function receiptLabel(chat: Conversation, message: Message): string {
  const seq = message.sequence;
  const others = chat.receipts?.others ?? [];
  if (!seq || !others.length) return "Sent";
  const read = chat.receipts?.readReceipts ? others.filter((o) => o.read !== null && o.read >= seq).length : 0;
  const delivered = others.filter((o) => (o.delivered !== null && o.delivered >= seq) || (o.read !== null && o.read >= seq)).length;
  if (read === others.length) return "Read";
  if (chat.group && read > 0) return `Read by ${read} of ${others.length}`;
  if (delivered === others.length) return "Delivered";
  return "Sent";
}

/** The sentence about read receipts in a chat's info (null: nothing to say). */
export function readReceiptNote(chat: Conversation, name: string): string {
  const setting = chat.receipts?.setting;
  if (!setting) return "";
  if (setting.scope === "group") {
    return setting.on
      ? "Everyone in this group sees who read a message."
      : "Nobody in this group sees who read a message. Delivered still shows.";
  }
  if (!setting.mine) return "Off: neither of you sees when the other read a message. Delivered still shows.";
  if (setting.peer === false) return `${name} turned read receipts off, so neither of you sees them. Delivered still shows.`;
  if (setting.peer !== true) return `They show once ${name} turns them on too.`;
  return "On for both of you: each of you sees when the other read a message.";
}
