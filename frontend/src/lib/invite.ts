/** External messenger routing for saved contacts. */
import { reachOrder } from "./private-messengers";
import type { LinkedAccount, SavedContact } from "./types";

const digits = (value: string) => value.replace(/[^\d]/g, "");
const MESSENGERS = new Set(["whatsapp", "telegram", "signal", "instagram"]);
/** Messenger priority for Message and Invite: end-to-end encrypted first. */
export const MESSENGER_PRIORITY = ["signal", "whatsapp", "telegram", "instagram"] as const;

/** The contact's preferred messenger account (Signal → WhatsApp → Telegram → Instagram). */
export function preferredMessenger(contact: Pick<SavedContact, "accounts" | "messengerOrder">): LinkedAccount | undefined {
  const accounts = (contact.accounts ?? []).filter((item) => MESSENGERS.has(item.platform));
  for (const platform of reachOrder(contact)) {
    const account = accounts.find((item) => item.platform === platform);
    if (account) return account;
  }
  return undefined;
}

export interface MessageTarget {
  kind: "signal" | "whatsapp" | "telegram" | "instagram" | "link" | "sms" | "email";
  href: string;
  label: string;
}

/**
 * "Message" for a saved contact without SocialHub: opens the leftmost way to reach them in the
 * owner's order (profile icons; default Signal → WhatsApp → Telegram → Instagram, then any
 * other saved link, then the phone number by SMS). Null when nothing usable is saved.
 */
export function messageTarget(contact: Pick<SavedContact, "phone" | "accounts" | "messengerOrder"> & { email?: string }): MessageTarget | null {
  const names = { signal: "Signal", whatsapp: "WhatsApp", telegram: "Telegram", instagram: "Instagram" } as const;
  const phone = contact.phone?.replace(/[^\d+]/g, "") ?? "";
  for (const key of reachOrder(contact)) {
    if (key in names) {
      const account = (contact.accounts ?? []).find((item) => item.platform === key);
      if (!account) continue;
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
      if (href) return { kind: key as MessageTarget["kind"], href, label: names[key as keyof typeof names] };
    } else if (key === "other") {
      const other = (contact.accounts ?? []).find((item) => !MESSENGERS.has(item.platform) && item.href);
      if (other?.href) return { kind: "link", href: other.href, label: other.label || "Link" }; // i18n-ignore: canonical text, shown through linkText()
    } else if (key === "phone" && digits(phone)) {
      return { kind: "sms", href: `sms:${phone}`, label: "SMS" };
    } else if (key === "email" && contact.email?.trim()) {
      return { kind: "email", href: `mailto:${contact.email.trim()}`, label: "Email" }; // i18n-ignore: canonical text
    }
  }
  return null;
}

/**
 * The chat link with the invite text filled in where the messenger's link supports it (WhatsApp,
 * SMS, email); everything else gets the plain chat link and the text has to be pasted.
 */
export function inviteHref(target: MessageTarget, text: string): { href: string; prefilled: boolean } {
  const body = encodeURIComponent(text);
  if (target.kind === "whatsapp") return { href: `${target.href}${target.href.includes("?") ? "&" : "?"}text=${body}`, prefilled: true };
  if (target.kind === "sms") return { href: `${target.href}${target.href.includes("?") ? "&" : "?"}body=${body}`, prefilled: true };
  if (target.kind === "email") return { href: `${target.href}?body=${body}`, prefilled: true };
  return { href: target.href, prefilled: false };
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
