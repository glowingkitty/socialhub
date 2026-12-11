/**
 * What the line under the sender's newest message says (docs/specs/chat-receipts.md; Apple
 * ChatReceiptsLogic.swift): Sent → Delivered → Read. One-to-one: Delivered once the other
 * person's device has it, Read once they read it (only while read receipts are on for both).
 * Groups: Delivered once every member has it, "Read by 2 of 4", then Read.
 */
import type { Conversation, Message } from "./types";
import { t } from "./i18n";

export function receiptLabel(chat: Conversation, message: Message): string {
  const seq = message.sequence;
  const others = chat.receipts?.others ?? [];
  if (!seq || !others.length) return t("chats.statusSent");
  const read = chat.receipts?.readReceipts ? others.filter((o) => o.read !== null && o.read >= seq).length : 0;
  const delivered = others.filter((o) => (o.delivered !== null && o.delivered >= seq) || (o.read !== null && o.read >= seq)).length;
  if (read === others.length) return t("chats.statusRead");
  if (chat.group && read > 0) return t("chats.statusReadBy", { read, total: others.length });
  if (delivered === others.length) return t("chats.statusDelivered");
  return t("chats.statusSent");
}

/** The sentence about read receipts in a chat's info (null: nothing to say). */
export function readReceiptNote(chat: Conversation, name: string): string {
  const setting = chat.receipts?.setting;
  if (!setting) return "";
  if (setting.scope === "group") {
    return setting.on
      ? t("chats.receiptsGroupOn")
      : t("chats.receiptsGroupOff");
  }
  if (!setting.mine) return t("chats.receiptsMineOff");
  if (setting.peer === false) return t("chats.receiptsPeerOff", { name });
  if (setting.peer !== true) return t("chats.receiptsPeerPending", { name });
  return t("chats.receiptsBothOn");
}
