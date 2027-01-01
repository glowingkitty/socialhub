/**
 * "What we keep, and why" (docs/specs/account-page.md). Every line is a fact about the server,
 * checked against crates/socialhub-server/src/privacy.rs on 1 January 2027: change both together.
 * Apple counterpart: KeptData.swift in SocialHubKit.
 */
import type { LucideName } from "../components/Lucide";
import type { PlainMessageKey } from "../i18n";

export interface Kept {
  id: string;
  /** `sealed`: encrypted on the device, we can't read it. */
  group: "sealed" | "open";
  icon: LucideName;
  what: PlainMessageKey;
  why: PlainMessageKey;
  until: PlainMessageKey;
  /** Only accounts, or only guests, have it. */
  only?: "account" | "guest";
}

const item = (id: string, group: Kept["group"], icon: LucideName, only?: Kept["only"]): Kept => {
  const key = `account.kept${id[0].toUpperCase()}${id.slice(1)}`;
  return { id, group, icon, only, what: key as PlainMessageKey, why: `${key}Why` as PlainMessageKey, until: `${key}Until` as PlainMessageKey };
};

export const KEPT: Kept[] = [
  item("chats", "sealed", "message-circle"),
  item("files", "sealed", "image"),
  item("posts", "sealed", "users"),
  item("contacts", "sealed", "book-user", "account"),
  item("backup", "sealed", "archive-restore", "account"),
  item("email", "open", "mail", "account"),
  item("device", "open", "smartphone", "guest"),
  item("connections", "open", "link"),
  item("calls", "open", "phone"),
  item("public", "open", "globe", "account"),
  item("events", "open", "calendar-check"),
  item("plan", "open", "receipt", "account"),
  item("devices", "open", "smartphone", "account"),
  item("security", "open", "shield-check", "account"),
  item("reports", "open", "flag"),
  item("questions", "open", "hand"),
  item("copies", "open", "hard-drive"),
];
export const keptItems = (account: boolean) => KEPT.filter(({ only }) => !only || only === (account ? "account" : "guest"));
