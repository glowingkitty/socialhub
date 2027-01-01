/**
 * Shape mapping between the UI's `SavedContact`/`ContactDraft` and the core's contact view.
 * Pure presentation mapping: no merge, sync or validation logic (that is in the core).
 */
import type { ContactDraft } from "../demo";
import type { ContactPlatform, GeoPoint, HomeAddress, LinkedAccount, MeetingPlace, SavedContact } from "../types";
import { socialProfilePlatform } from "../contact-links";
import type { CoreAccount, CoreContact, CoreContactForm, CorePlace, SharedProfile } from "./types";
import { parseContactLink } from "../contact-links";

const point = (p: { latitude?: number; longitude?: number }) =>
  typeof p.latitude === "number" && typeof p.longitude === "number" ? { latitude: p.latitude, longitude: p.longitude } : {};
const clean = <T extends object>(o: T): T =>
  Object.fromEntries(Object.entries(o).filter(([, v]) => v !== undefined && v !== null && v !== "")) as T;

/** A core place (display form, decimal coordinates) as a home address. */
export const homeFromPlace = (p: CorePlace): HomeAddress =>
  clean<HomeAddress>({ label: p.label ?? "", street: p.street, housenumber: p.housenumber, postcode: p.postcode, city: p.city, country: p.country, source: (p.source as HomeAddress["source"]) || "typed", ...point(p) });
/** A home address as the core place `home_address_set` takes. */
export const placeFromHome = (h: HomeAddress): CorePlace =>
  clean({ label: h.label, street: h.street, housenumber: h.housenumber, postcode: h.postcode, city: h.city, country: h.country, source: h.source, ...point(h) });

/** Photo ids of core contacts resolve through the worker (`photo-store.ts`), never IndexedDB. */
export const corePhotoId = (contact: Pick<CoreContact, "id" | "photo">) =>
  contact.photo ? `core:${contact.id}:${contact.photo.object_id}` : undefined;

export function toSavedContact(c: CoreContact): SavedContact {
  const homeCityPoints: Record<string, GeoPoint> = {};
  for (const city of c.home_cities) {
    if (city.name && typeof city.latitude === "number" && typeof city.longitude === "number")
      homeCityPoints[city.name] = { latitude: city.latitude, longitude: city.longitude };
  }
  const met = c.met
    ? clean<MeetingPlace>({ name: c.met.name ?? "", date: c.met.date, address: c.met.address, city: c.met.city, country: c.met.country, source: (c.met.source as MeetingPlace["source"]) || "typed", spaceId: c.met.space_id, eventId: c.met.event_id, ...point(c.met) })
    : null;
  const home = c.home_address
    ? clean<HomeAddress>({ label: c.home_address.label ?? "", street: c.home_address.street, housenumber: c.home_address.housenumber, postcode: c.home_address.postcode, city: c.home_address.city, country: c.home_address.country, source: (c.home_address.source as HomeAddress["source"]) || "typed", ...point(c.home_address) })
    : null;
  const accounts: LinkedAccount[] = c.accounts.map((a) => ({
    id: a.id ?? `${a.platform}:${a.raw}`,
    platform: a.platform === "link" ? socialProfilePlatform(a.kind ?? "") ?? "link" : a.platform as ContactPlatform,
    kind: a.kind ?? "",
    raw: a.raw,
    href: a.href ?? null,
    label: a.label ?? a.raw,
    ...(a.handle ? { handle: a.handle } : {}),
    ...(a.phone ? { phone: a.phone } : {}),
    ...(a.note ? { note: a.note } : {}),
    addedAt: a.added_at ? new Date(a.added_at).toISOString() : (c.created_at ?? ""),
    via: (a.via as LinkedAccount["via"]) || "typed",
  }));
  return {
    id: c.id,
    name: c.name,
    email: c.email ?? "",
    phone: c.phone ?? "",
    notes: c.notes ?? "",
    ...(c.birthday ? { birthday: c.birthday } : {}),
    accounts,
    addedAt: c.created_at ?? undefined,
    updatedAt: c.updated_at ?? undefined,
    photoId: corePhotoId(c),
    backgroundId: c.background ? `core-background:${c.id}:${c.background}` : undefined,
    homeCities: c.home_cities.map((city) => city.name ?? "").filter(Boolean),
    meetingPlace: met,
    homeAddress: home,
    ...(Object.keys(homeCityPoints).length ? { homeCityPoints } : {}),
    notMet: c.relationship === "contact",
    imported: c.imported,
    closeFriend: c.relationship === "close_friend",
    ...(c.messenger_order?.length ? { messengerOrder: c.messenger_order } : {}),
  };
}

const account = (a: LinkedAccount, keepId: boolean): CoreAccount =>
  clean({ id: keepId ? a.id : undefined, platform: socialProfilePlatform(a.kind) ? "link" : a.platform, kind: a.kind, raw: a.raw, href: a.href ?? undefined, label: a.label, handle: a.handle, phone: a.phone, note: a.note, via: a.via });

/** Draft → whole-contact form; account ids are kept only for accounts the core already has. */
/** "Where we met" in the core's form. */
export const toCorePlace = (place: MeetingPlace): CorePlace =>
  clean({ date: place.date, name: place.name, address: place.address, city: place.city, country: place.country, source: place.source, space_id: place.spaceId, event_id: place.eventId, ...point(place) });

export function toCoreForm(draft: ContactDraft, existing?: SavedContact): CoreContactForm {
  const known = new Set(existing?.accounts?.map((a) => a.id) ?? []);
  const cities = draft.homeCities.map((name) => name.trim()).filter(Boolean);
  const met: CorePlace | null = draft.meetingPlace ? toCorePlace(draft.meetingPlace) : null;
  const home: CorePlace | null = draft.homeAddress
    ? clean({ label: draft.homeAddress.label, street: draft.homeAddress.street, housenumber: draft.homeAddress.housenumber, postcode: draft.homeAddress.postcode, city: draft.homeAddress.city, country: draft.homeAddress.country, source: draft.homeAddress.source, ...point(draft.homeAddress) })
    : null;
  return {
    name: draft.name.trim(),
    phone: draft.phone.trim(),
    email: draft.email?.trim(),
    notes: draft.notes?.trim(),
    birthday: draft.birthday ?? null,
    ...(draft.closeFriend !== undefined ? { relationship: draft.closeFriend ? "close_friend" : "met" } : {}),
    ...(draft.messengerOrder ? { messenger_order: draft.messengerOrder } : {}),
    home_cities: cities.map((name) => clean({ name, ...point(draft.homeCityPoints[name] ?? {}) })),
    home_address: home,
    met,
    accounts: draft.accounts.map((a) => account(a, known.has(a.id))),
  };
}

/**
 * A decrypted private profile (what someone shares by QR) → the new contact's prefill. Every
 * account is marked `via: "shared"`: About me shows it without the lock (only your own
 * additions get one). Phone and email arrive as tel:/mailto: links.
 */
export function sharedToDraft(shared: SharedProfile): Partial<ContactDraft> {
  const now = new Date().toISOString();
  const accounts: LinkedAccount[] = (shared.accounts ?? []).map((a, index) => ({
    id: a.id ?? `shared-${index}-${a.platform}`,
    platform: a.platform as ContactPlatform,
    kind: a.kind ?? "",
    raw: a.raw,
    href: a.href ?? null,
    label: a.label ?? a.raw,
    ...(a.handle ? { handle: a.handle } : {}),
    ...(a.phone ? { phone: a.phone } : {}),
    addedAt: now,
    via: "shared" as const,
  }));
  for (const [kind, value] of [["tel", shared.phone], ["mailto", shared.email]] as const) {
    const parsed = value ? parseContactLink(`${kind}:${value.replace(/\s+/g, "")}`) : null;
    if (parsed?.href) accounts.push({ ...parsed, id: `shared-${kind}`, addedAt: now, via: "shared" });
  }
  const city = shared.home_city?.name ?? shared.home_city?.label;
  const photo = typeof shared.photo === "string" ? shared.photo : shared.photo?.data;
  const mime = typeof shared.photo === "object" && shared.photo ? shared.photo.mime : "image/jpeg";
  let blob: Blob | undefined;
  if (photo) {
    const base64 = photo.replace(/^data:[^,]*,/, "");
    const bytes = Uint8Array.from(atob(base64), (char) => char.charCodeAt(0));
    blob = new Blob([bytes], { type: mime });
  }
  return clean({
    name: shared.name ?? shared.username ?? undefined,
    accounts,
    homeCities: city ? [city] : undefined,
    homeCityPoints: city && shared.home_city ? Object.fromEntries(Object.keys(point(shared.home_city)).length ? [[city, point(shared.home_city) as GeoPoint]] : []) : undefined,
    photo: blob,
  }) as Partial<ContactDraft>;
}
