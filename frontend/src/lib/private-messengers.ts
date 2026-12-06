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
export const MESSENGER_FIELDS: { id: MessengerField; label: string; placeholder: string }[] = [
  { id: "signal", label: "Signal", placeholder: "Username, phone number or link" },
  { id: "whatsapp", label: "WhatsApp", placeholder: "International phone number or link" },
  { id: "telegram", label: "Telegram", placeholder: "Username, phone number or link" },
  { id: "instagram", label: "Instagram", placeholder: "@username" },
  { id: "bluesky", label: "Bluesky", placeholder: "@name.bsky.social" },
  { id: "mastodon", label: "Mastodon", placeholder: "@name@mastodon.social" },
  { id: "phone", label: "Phone", placeholder: "+49 151 2345678" },
  { id: "email", label: "Email", placeholder: "name@example.org" },
  { id: "other", label: "Other link", placeholder: "https://…" },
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

/** The entries in priority order (messengers first, then the other link, phone and email). */
export function messengerEntries(contact: Pick<SavedContact, "accounts" | "phone" | "email"> | undefined): MessengerEntry[] {
  if (!contact) return [];
  const order = MESSENGER_FIELDS.map(({ id }) => id);
  const entries: MessengerEntry[] = (contact.accounts ?? []).flatMap((account) => {
    const field = fieldOf(account);
    return field ? [{ id: account.id, field, profilePlatform: socialProfilePlatform(account.kind), value: account.label, href: account.href, note: account.note, shared: account.via === "shared" }] : [];
  });
  const phone = contact.phone?.trim();
  if (phone) entries.push({ id: "phone", field: "phone", value: phone, href: `tel:${phone.replace(/[^\d+]/g, "")}` });
  const email = contact.email?.trim();
  if (email) entries.push({ id: "email", field: "email", value: email, href: `mailto:${email}` });
  const rank = (field: MessengerField) => (field === "other" ? order.indexOf("phone") - 0.5 : order.indexOf(field));
  return entries.sort((a, b) => rank(a.field) - rank(b.field));
}

export function messengerCaption(entry: MessengerEntry): string {
  if (entry.profilePlatform) return platformInfo[entry.profilePlatform].name;
  if (entry.field === "other" && entry.href) {
    try {
      return new URL(entry.href).hostname.replace(/^www\./, "") || "Link";
    } catch {
      return "Link";
    }
  }
  return MESSENGER_FIELDS.find(({ id }) => id === entry.field)?.label ?? "Link";
}

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

/**
 * Add (or, with `replacing`, change) one entry. Returns the new draft or a user-facing error.
 * An account that is already saved is not added twice.
 */
export function withMessenger(draft: ContactDraft, field: MessengerField, text: string, replacing?: string, now = new Date()): ContactDraft | { error: string } {
  const value = text.trim();
  if (!value) return { error: "Type a value first." };
  let next = replacing ? withoutMessenger(draft, replacing) : { ...draft, accounts: [...draft.accounts] };
  if (field === "phone") {
    if ((value.match(/\d/g) ?? []).length < 5 || !/^[+\d\s().-]+$/.test(value)) return { error: "Type a phone number, e.g. +49 151 2345678." };
    return { ...next, phone: value };
  }
  if (field === "email") {
    if (!EMAIL.test(value)) return { error: "Type an email address, e.g. name@example.org." };
    return { ...next, email: value };
  }
  // A pasted share text ("My Signal: https://signal.me/#eu/…") counts as its link.
  const token = /\s/.test(value)
    ? value.split(/\s+/).find((word) => { const found = parseContactLink(word); return found?.platform === field && !!found.href; })
    : undefined;
  const link = parseContactLink(token ?? value);
  const parsed = field === "other" || (link?.platform === field && link.href) ? link : typedAccount(field, value);
  if (!parsed || "error" in parsed) return { error: parsed?.error ?? "Type a value first." };
  // "Other": any safe link (a pasted messenger link keeps its platform).
  if (field === "other" && !parsed.href) return { error: "Paste a link that starts with https://." };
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
  return { id: `profile-${personId}`, platform: "text", kind: PROFILE_LINK, raw: personId, href: null, label: "SocialHub profile", addedAt: now.toISOString(), via: "typed" };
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
