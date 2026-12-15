/**
 * "Invite <name> to SocialHub": pick the contact's preferred messenger (Signal → WhatsApp
 * → Telegram → Instagram, then the phone number) and build a link that
 * opens it with the invite prefilled where the platform allows it. Platforms that can't
 * prefill (Signal, Instagram, opaque WhatsApp links) get the text copied first, then their
 * chat/profile link opens. Without any messenger the native share sheet (or copying) is
 * the fallback. Pure: opening, copying and sharing happen in `sendInvite`.
 */
import type { LinkedAccount, SavedContact } from "./types";
import { isCoreSignalLink } from "./contact-links";

/** Demo invite link on a reserved example domain (no personal data in it). */
export const DEMO_INVITE_LINK = "https://socialhub.example/invite/demo";

export type InviteKind = "whatsapp" | "telegram" | "sms" | "signal" | "instagram" | "share";
export interface InviteTarget {
  kind: InviteKind;
  /** Link to open; null for the share sheet fallback. */
  href: string | null;
  /** The invite text is already in the link (no copy needed). */
  prefilled: boolean;
  /** The full invite text (message + link), copied when not prefilled. */
  copyText: string;
  url: string;
  /** Message without the link (Telegram's share link carries them separately). */
  message: string;
}

/**
 * The words of an invite. This module stays free of the i18n runtime (unit specs run it in
 * Node), so the English defaults live here and the app passes translated words
 * (`inviteWords()` in components/InviteSheet.tsx).
 */
export interface InviteWords {
  message: (firstName: string) => string;
  copied: string;
  shareTitle: string;
}

export function inviteMessage(firstName: string) {
  const greeting = firstName ? `Hi ${firstName}!` : "Hi!"; // i18n-ignore: English default, see InviteWords
  return `${greeting} I’m keeping in touch on SocialHub, a small app for the people you’ve met. Join me there:`; // i18n-ignore: English default, see InviteWords
}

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

/** The invite for this contact's first saved messenger. */
export function inviteTarget(contact: Pick<SavedContact, "name" | "phone" | "accounts">, firstName = contact.name.trim().split(/\s+/)[0] ?? "", link = DEMO_INVITE_LINK, words?: Pick<InviteWords, "message">): InviteTarget {
  const message = (words?.message ?? inviteMessage)(firstName);
  const copyText = `${message} ${link}`;
  const text = encodeURIComponent(copyText);
  const phone = contact.phone?.trim() ?? "";
  // Messenger priority (encrypted first), then the phone number.
  const account = preferredMessenger(contact);
  if (account?.platform === "whatsapp") {
    const number = digits(account.phone ?? "");
    if (number) return { kind: "whatsapp", href: `https://wa.me/${number}?text=${text}`, prefilled: true, copyText, url: link, message };
    // Opaque QR/business/channel links can't carry text: copy, then open the link.
    return { kind: "whatsapp", href: account.href, prefilled: false, copyText, url: link, message };
  }
  if (account?.platform === "telegram")
    return {
      kind: "telegram",
      href: `https://t.me/share/url?url=${encodeURIComponent(link)}&text=${encodeURIComponent(message)}`,
      prefilled: true,
      copyText,
      url: link,
      message,
    };
  if (account?.platform === "signal" || account?.platform === "instagram")
    return { kind: account.platform, href: account.href, prefilled: false, copyText, url: link, message };
  if (digits(phone)) {
    const number = phone.replace(/[^\d+]/g, "");
    return { kind: "sms", href: `sms:${number}?&body=${text}`, prefilled: true, copyText, url: link, message };
  }
  return { kind: "share", href: null, prefilled: false, copyText, url: link, message };
}

export type ContactInviteChannel = "whatsapp" | "signal" | "sms" | "share";

export function contactInviteTargets(contact: Pick<SavedContact, "phone" | "accounts">, link: string, words: InviteWords) {
  // Keep the text safe to forward. The recipient's number is used only by the chosen
  // messenger, and only international numbers can address a WhatsApp or Signal chat.
  const message = words.message("");
  const copyText = `${message} ${link}`;
  const base = { message, copyText, url: link };
  const encoded = encodeURIComponent(copyText);
  const number = (raw = "") => {
    const trimmed = raw.trim();
    if (!/^(?:\+|00)[0-9 ().-]+$/.test(trimmed)) return "";
    const normalized = digits(trimmed.replace(/^00/, ""));
    return /^[1-9][0-9]{6,14}$/.test(normalized) ? normalized : "";
  };
  const sms = contact.phone?.replace(/[^\d+]/g, "") ?? "";
  const phone = number(contact.phone);
  const whatsapp = contact.accounts?.find((account) => account.platform === "whatsapp" && number(account.phone));
  const whatsappNumber = (whatsapp && number(whatsapp.phone)) || phone;
  const signal = contact.accounts?.find((account) =>
    account.platform === "signal" && account.href && isCoreSignalLink(account.href)
  )?.href || (phone ? `https://signal.me/#p/+${phone}` : null);
  const targets: (InviteTarget & { kind: ContactInviteChannel })[] = [];
  if (whatsappNumber) targets.push({ ...base, kind: "whatsapp", href: `https://wa.me/${whatsappNumber}?text=${encoded}`, prefilled: true });
  if (signal) targets.push({ ...base, kind: "signal", href: signal, prefilled: false });
  if (digits(sms)) targets.push({ ...base, kind: "sms", href: `sms:${sms}`, prefilled: false });
  targets.push({ ...base, kind: "share", href: null, prefilled: false });
  return targets;
}

export interface InviteEnvironment {
  open: (href: string) => void;
  copy: (text: string) => Promise<void>;
  share?: (data: ShareData) => Promise<void>;
  toast: (message: string) => void;
  /** Translated toast and share-sheet title (English defaults otherwise). */
  words?: Pick<InviteWords, "copied" | "shareTitle">;
}

export const INVITE_COPIED = "Invite copied, paste it in the chat"; // i18n-ignore: English default, see InviteWords

/** Carry out an invite: open the prefilled link, or copy + toast + open, or share. */
export async function sendInvite(target: InviteTarget, env: InviteEnvironment) {
  if (target.prefilled && target.href) {
    env.open(target.href);
    return "opened";
  }
  if (target.href) {
    // Copy first (still inside the tap), then open the chat/profile link.
    await env.copy(target.copyText);
    env.toast(env.words?.copied ?? INVITE_COPIED);
    env.open(target.href);
    return "copied";
  }
  if (env.share) {
    try {
      await env.share({ title: env.words?.shareTitle ?? "Join me on SocialHub" /* i18n-ignore: English default */, text: target.message, url: target.url });
      return "shared";
    } catch (error) {
      // Dismissing the sheet is a choice, not a failure.
      if ((error as DOMException)?.name === "AbortError") return "dismissed";
    }
  }
  await env.copy(target.copyText);
  env.toast(env.words?.copied ?? INVITE_COPIED);
  return "copied";
}

/** The browser environment for `sendInvite`. */
export function browserInviteEnvironment(toast: (message: string) => void): InviteEnvironment {
  return {
    open: (href) => {
      if (/^(sms|tel):/.test(href)) window.location.href = href;
      else window.open(href, "_blank", "noopener,noreferrer");
    },
    copy: (text) => navigator.clipboard?.writeText(text) ?? Promise.reject(new Error("No clipboard")),
    share: typeof navigator.share === "function" ? (data) => navigator.share(data) : undefined,
    toast,
  };
}
