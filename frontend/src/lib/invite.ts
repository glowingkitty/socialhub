/** External messenger routing for saved contacts. */
import type { LinkedAccount, SavedContact } from "./types";

const digits = (value: string) => value.replace(/[^\d]/g, "");
const MESSENGERS = new Set(["whatsapp", "telegram", "signal", "instagram"]);
/** Messenger priority for Message and Invite: end-to-end encrypted first. */
export const MESSENGER_PRIORITY = ["signal", "whatsapp", "telegram", "instagram"] as const;

/** The contact's preferred messenger account (Signal → WhatsApp → Telegram → Instagram). */
export function preferredMessenger(contact: Pick<SavedContact, "accounts">): LinkedAccount | undefined {
  const accounts = (contact.accounts ?? []).filter((item) => MESSENGERS.has(item.platform));
  for (const platform of MESSENGER_PRIORITY) {
    const account = accounts.find((item) => item.platform === platform);
    if (account) return account;
  }
  return undefined;
}

export interface MessageTarget {
  kind: "signal" | "whatsapp" | "telegram" | "instagram" | "link" | "sms";
  href: string;
  label: string;
}

/**
 * "Message" for a saved contact without SocialHub: opens their messenger directly, by
 * priority (Signal → WhatsApp → Telegram → Instagram, then any other saved link, then
 * the phone number by SMS). Null when nothing is saved.
 */
export function messageTarget(contact: Pick<SavedContact, "phone" | "accounts">): MessageTarget | null {
  const account = preferredMessenger(contact);
  if (account) {
    const handle = account.handle?.replace(/^@/, "");
    const number = digits(account.phone ?? "");
    const href =
      account.platform === "whatsapp" && number
        ? `https://wa.me/${number}`
        : account.platform === "telegram" && handle
          ? `https://t.me/${handle}`
          : account.platform === "instagram" && handle
            ? `https://instagram.com/${handle}`
            : account.href;
    const names = { signal: "Signal", whatsapp: "WhatsApp", telegram: "Telegram", instagram: "Instagram" } as const;
    if (href) return { kind: account.platform as MessageTarget["kind"], href, label: names[account.platform as keyof typeof names] };
  }
  const other = (contact.accounts ?? []).find((item) => !MESSENGERS.has(item.platform) && item.href);
  if (other?.href) return { kind: "link", href: other.href, label: other.label || "Link" }; // i18n-ignore: canonical text, shown through linkText()
  const phone = contact.phone?.replace(/[^\d+]/g, "") ?? "";
  if (digits(phone)) return { kind: "sms", href: `sms:${phone}`, label: "SMS" };
  return null;
}

/** Copy starts in the tap handler, including when generating the link takes a network round trip. */
export async function copyContactInvite(message: Promise<string>): Promise<void> {
  const clipboard = navigator.clipboard;
  if (typeof ClipboardItem === "function" && clipboard?.write) {
    await clipboard.write([new ClipboardItem({
      "text/plain": message.then((text) => new Blob([text], { type: "text/plain" })),
    })]);
  } else {
    await clipboard.writeText(await message);
  }
}

export function openContactChat(href: string) {
  if (/^(sms|tel):/.test(href) || navigator.userActivation?.isActive === false) location.assign(href);
  else window.open(href, "_blank", "noopener,noreferrer");
}

export const DEMO_INVITE_LINK = "https://socialhub.example/invite/demo";
