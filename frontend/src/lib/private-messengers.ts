/**
 * Your own way to reach a contact: Signal, WhatsApp, Telegram, Instagram, phone, email and one
 * free "other" link, added by you even if they never shared them.
 *
 * These are private to you. They live in your own contact data: for a saved contact in that
 * contact, for a SocialHub person in a contact record linked to their profile (`PROFILE_LINK`).
 * Contact records are end-to-end encrypted and synced only between your own devices (accounts)
 * or kept on this device (guests, the fixtures demo) — docs/specs/contact-sync.md. They are never
 * part of your public profile, peer cards, connection requests or any exchange.
 *
 * They use the same fields as everything else (`accounts`, `phone`, `email`), so the Message and
 * Invite priority (`invite.ts`: Signal → WhatsApp → Telegram → Instagram → link → SMS) and the
 * Signal and Telegram import (merged by phone and account, no duplicates) work on them unchanged.
 */
import { parseContactLink, platformInfo, sameAccount, socialProfilePlatform, typedAccount, type TypedPlatform } from "./contact-links";
import type { ContactDraft } from "./demo";
import type { ContactPlatform, LinkedAccount, SavedContact } from "./types";

export type MessengerField = TypedPlatform | "phone" | "email" | "other";
/**
 * Labels, placeholders and errors here are canonical English (this module stays free of the i18n
 * runtime for the unit specs); the UI shows them through `messengerFieldLabel`,
 * `messengerPlaceholder`, `messengerCaptionText` and `messengerErrorText` (components/PrivateMessengers.tsx).
 */
export const MESSENGER_FIELDS: { id: MessengerField; label: string; placeholder: string }[] = [
  { id: "signal", label: "Signal", placeholder: "Username, phone number or link" }, // i18n-ignore: canonical text
  { id: "whatsapp", label: "WhatsApp", placeholder: "International phone number or link" }, // i18n-ignore: canonical text
  { id: "telegram", label: "Telegram", placeholder: "Username, phone number or link" }, // i18n-ignore: canonical text
  { id: "instagram", label: "Instagram", placeholder: "@username" }, // i18n-ignore: canonical text
  { id: "bluesky", label: "Bluesky", placeholder: "@name.bsky.social" }, // i18n-ignore: canonical text
  { id: "mastodon", label: "Mastodon", placeholder: "@name@mastodon.social" }, // i18n-ignore: canonical text
  { id: "phone", label: "Phone", placeholder: "+49 151 2345678" }, // i18n-ignore: canonical text
  { id: "email", label: "Email", placeholder: "name@example.org" }, // i18n-ignore: canonical text
  { id: "other", label: "Other link", placeholder: "https://…" }, // i18n-ignore: canonical text
];

/** The account kind that links a private contact record to a SocialHub profile. */
export const PROFILE_LINK = "socialhub-profile";

export function linkedProfileId(contact: SavedContact): string | undefined {
  return contact.accounts?.find((account) => account.kind === PROFILE_LINK)?.raw;
}
/**
 * Private records for SocialHub people are shown on that person, never as their own card.
 * With `people`, only when that person is there (a scanned contact still waiting for the
 * other side to accept stays a card of its own until then).
 */
export function isProfileLink(contact: SavedContact, people?: { id: string }[]): boolean {
  const id = linkedProfileId(contact);
  return !!id && (!people || people.some((person) => person.id === id));
}
export function privateRecordFor(personId: string, contacts: SavedContact[]): SavedContact | undefined {
  return contacts.find((contact) => linkedProfileId(contact) === personId);
}

export interface MessengerEntry {
  /** Account id, or "phone" / "email". */
  id: string;
  field: MessengerField;
  profilePlatform?: ContactPlatform;
  value: string;
  href: string | null;
  note?: string;
  /** The person shared it themselves (private profile from their QR); otherwise only you added it. */
  shared?: boolean;
}

function fieldOf(account: LinkedAccount): MessengerField | null {
  if (account.kind === PROFILE_LINK) return null;
  if (account.platform === "signal" || account.platform === "whatsapp" || account.platform === "telegram" ||
      account.platform === "instagram" || account.platform === "bluesky" || account.platform === "mastodon")
    return account.platform;
  if (account.kind === "socialhub-peer") return null;
  // Shared phone numbers and email addresses arrive as tel:/mailto: links.
  if (account.platform === "link" && account.kind === "tel") return "phone";
  if (account.platform === "link" && account.kind === "mailto") return "email";
  // Other links and saved text (e.g. an opaque QR code) show as "Other".
  return "other";
}

/** Default priority: encrypted messengers first, then the other link, phone and email. */
export const DEFAULT_REACH_ORDER: MessengerField[] = ["signal", "whatsapp", "telegram", "instagram", "bluesky", "mastodon", "other", "phone", "email"];

/**
 * The owner's priority of ways to reach a contact: the stored `messengerOrder` (platform keys,
 * part of the encrypted contact data), then every key not listed, in the default order. The
 * leftmost is the one "Message" uses (also Spotlight, Siri, catch-up and birthday actions).
 */
export function reachOrder(contact?: { messengerOrder?: string[] }): string[] {
  const listed = (contact?.messengerOrder ?? []).filter((key) => (DEFAULT_REACH_ORDER as string[]).includes(key));
  return [...new Set([...listed, ...DEFAULT_REACH_ORDER])];
}

/** Entries sorted by the owner's order (stable inside one platform). */
export function orderEntries<T extends { field: MessengerField }>(entries: T[], order?: string[]): T[] {
  const keys = reachOrder({ messengerOrder: order });
  return entries.map((entry, index) => ({ entry, index })).sort((a, b) => keys.indexOf(a.entry.field) - keys.indexOf(b.entry.field) || a.index - b.index).map(({ entry }) => entry);
}

/** A draft whose order is the given entries' order (first occurrence of each platform). */
export function withReachOrder(draft: ContactDraft, entries: { field: MessengerField }[]): ContactDraft {
  return { ...draft, messengerOrder: [...new Set(entries.map(({ field }) => field as string))] };
}

/** The entries in priority order (the owner's order, else messengers first, then the other link, phone and email). */
export function messengerEntries(contact: Pick<SavedContact, "accounts" | "phone" | "email" | "messengerOrder"> | undefined): MessengerEntry[] {
  if (!contact) return [];
  const entries: MessengerEntry[] = (contact.accounts ?? []).flatMap((account) => {
    const field = fieldOf(account);
    return field ? [{ id: account.id, field, profilePlatform: socialProfilePlatform(account.kind), value: account.label, href: account.href, note: account.note, shared: account.via === "shared" }] : [];
  });
  const phone = contact.phone?.trim();
  if (phone) entries.push({ id: "phone", field: "phone", value: phone, href: `tel:${phone.replace(/[^\d+]/g, "")}` });
  const email = contact.email?.trim();
  if (email) entries.push({ id: "email", field: "email", value: email, href: `mailto:${email}` });
  return orderEntries(entries, contact.messengerOrder);
}

export function messengerCaption(entry: MessengerEntry): string {
  if (entry.profilePlatform) return platformInfo[entry.profilePlatform].name;
  if (entry.field === "other" && entry.href) {
    try {
      return new URL(entry.href).hostname.replace(/^www\./, "") || "Link"; // i18n-ignore: canonical text
    } catch {
      return "Link"; // i18n-ignore: canonical text
    }
  }
  return MESSENGER_FIELDS.find(({ id }) => id === entry.field)?.label ?? "Link"; // i18n-ignore: canonical text
}

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * Add (or, with `replacing`, change) one entry. Returns the new draft or a user-facing error.
 * An account that is already saved is not added twice.
 */
export function withMessenger(draft: ContactDraft, field: MessengerField, text: string, replacing?: string, now = new Date()): ContactDraft | { error: string } {
  const value = text.trim();
  if (!value) return { error: "Type a value first." }; // i18n-ignore: canonical text
  let next = replacing ? withoutMessenger(draft, replacing) : { ...draft, accounts: [...draft.accounts] };
  if (field === "phone") {
    if ((value.match(/\d/g) ?? []).length < 5 || !/^[+\d\s().-]+$/.test(value)) return { error: "Type a phone number, e.g. +49 151 2345678." }; // i18n-ignore: canonical text
    return { ...next, phone: value };
  }
  if (field === "email") {
    if (!EMAIL.test(value)) return { error: "Type an email address, e.g. name@example.org." }; // i18n-ignore: canonical text
    return { ...next, email: value };
  }
  // A pasted share text ("My Signal: https://signal.me/#eu/…") counts as its link.
  const token = /\s/.test(value)
    ? value.split(/\s+/).find((word) => { const found = parseContactLink(word); return found?.platform === field && !!found.href; })
    : undefined;
  const link = parseContactLink(token ?? value);
  const parsed = field === "other" || (link?.platform === field && link.href) ? link : typedAccount(field, value);
  if (!parsed || "error" in parsed) return { error: parsed?.error ?? "Type a value first." }; // i18n-ignore: canonical text
  // "Other": any safe link (a pasted messenger link keeps its platform).
  if (field === "other" && !parsed.href) return { error: "Paste a link that starts with https://." }; // i18n-ignore: canonical text
  const account: LinkedAccount = { ...parsed, id: crypto.randomUUID(), addedAt: now.toISOString(), via: "typed" };
  if (!next.accounts.some((existing) => sameAccount(existing, account))) next = { ...next, accounts: [...next.accounts, account] };
  return next;
}

export function withoutMessenger(draft: ContactDraft, id: string): ContactDraft {
  if (id === "phone") return { ...draft, phone: "" };
  if (id === "email") return { ...draft, email: "" };
  return { ...draft, accounts: draft.accounts.filter((account) => account.id !== id) };
}

/** A new private record for a SocialHub person (only ever stored in your own contact data). */
export function profileLinkAccount(personId: string, now = new Date()): LinkedAccount {
  return { id: `profile-${personId}`, platform: "text", kind: PROFILE_LINK, raw: personId, href: null, label: "SocialHub profile", addedAt: now.toISOString(), via: "typed" }; // i18n-ignore: canonical text
}

/** What a fixture person shares with people they met (the demo's stand-in for a private profile). */
export function fixtureSharedEntries(contacts: { phone?: string; signal?: string; instagram?: string; email?: string } | undefined): MessengerEntry[] {
  if (!contacts) return [];
  const entries: MessengerEntry[] = [];
  if (contacts.signal) entries.push({ id: "shared-signal", field: "signal", value: contacts.signal, href: null, shared: true });
  if (contacts.instagram) {
    const handle = contacts.instagram.replace(/^@/, "");
    entries.push({ id: "shared-instagram", field: "instagram", value: `@${handle}`, href: `https://www.instagram.com/${handle}/`, shared: true });
  }
  if (contacts.phone) entries.push({ id: "shared-phone", field: "phone", value: contacts.phone, href: `tel:${contacts.phone.replace(/[^\d+]/g, "")}`, shared: true });
  if (contacts.email) entries.push({ id: "shared-email", field: "email", value: contacts.email, href: `mailto:${contacts.email}`, shared: true });
  return entries;
}
