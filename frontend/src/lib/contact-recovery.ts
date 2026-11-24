import type { SavedContact } from "./types";
import { wellFormed } from "./unicode";

function record(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function sanitize(value: unknown): unknown {
  if (typeof value === "string") return wellFormed(value);
  if (Array.isArray(value)) return value.map(sanitize);
  if (record(value)) return Object.fromEntries(Object.entries(value).map(([key, field]) => [wellFormed(key), sanitize(field)]));
  return value;
}

const platforms = new Set(["signal", "instagram", "whatsapp", "telegram", "link", "text"]);
const sources = new Set(["camera", "photo", "paste", "typed"]);

function repairContact(value: unknown): SavedContact | undefined {
  if (!record(value) || typeof value.id !== "string" || !value.id) return;
  const contact = sanitize(value) as Record<string, unknown>;
  for (const key of ["name", "phone", "email", "notes"]) {
    if (typeof contact[key] !== "string") contact[key] = "";
  }
  for (const key of ["context", "photoId", "addedAt", "updatedAt"]) {
    if (typeof contact[key] !== "string") delete contact[key];
  }
  if (contact.homeCities !== undefined) {
    contact.homeCities = Array.isArray(contact.homeCities)
      ? contact.homeCities.filter((city) => typeof city === "string")
      : [];
  }
  for (const key of ["meetingPlace", "homeAddress", "location", "homeCityPoints"]) {
    const value = contact[key];
    if (value !== null && !record(value)) delete contact[key];
    if (record(value)) {
      for (const field of ["name", "date", "label", "address", "city", "country", "street", "housenumber", "postcode"]) {
        if (typeof value[field] !== "string") delete value[field];
      }
    }
  }
  if (record(contact.meetingPlace) && typeof contact.meetingPlace.name !== "string") delete contact.meetingPlace;
  if (record(contact.homeAddress) && typeof contact.homeAddress.label !== "string") delete contact.homeAddress;
  if (contact.accounts !== undefined) {
    contact.accounts = Array.isArray(contact.accounts) ? contact.accounts.filter((account) => {
      if (!record(account) ||
          !["id", "platform", "kind", "raw", "label", "via", "addedAt"].every((key) => typeof account[key] === "string") ||
          !platforms.has(String(account.platform)) || !sources.has(String(account.via))) return false;
      for (const key of ["phone", "handle", "note"]) if (typeof account[key] !== "string") delete account[key];
      if (typeof account.href !== "string") account.href = null;
      return true;
    }) : [];
  }
  const repaired = contact as unknown as SavedContact;
  // The previous importer wrote this exact note with its linked Signal phone.
  // Undated legacy records may be indistinguishable from manually added contacts.
  if (/^Last contact on Signal: \d{4}-\d{2}-\d{2}$/.test(repaired.notes) &&
      repaired.accounts?.some((account) => account.platform === "signal" &&
        account.href === `https://signal.me/#p/${repaired.phone}`)) repaired.importSource = "signal";
  return repaired;
}

export function repairContacts(value: unknown) {
  const contacts: SavedContact[] = [];
  let repaired = 0;
  let skipped = 0;
  const ids = new Set<string>();
  if (!Array.isArray(value)) return { contacts, repaired, skipped: value === undefined ? 0 : 1 };
  for (const row of value) {
    try {
      const contact = repairContact(row);
      if (contact && !ids.has(contact.id)) {
        contacts.push(contact);
        ids.add(contact.id);
        if (JSON.stringify(row) !== JSON.stringify(contact)) repaired++;
        continue;
      }
    } catch {
      // Keep the rest of the book even if one record cannot be inspected.
    }
    skipped++;
  }
  return { contacts, repaired, skipped };
}
