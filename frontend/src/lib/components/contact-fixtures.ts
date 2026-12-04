/** Fictional sample accounts and contacts for previews and tests (example handles, no real people). */
import { parseContactLink } from "#lib/contact-links";
import type { AccountSource, LinkedAccount, SavedContact } from "#lib/types";

export function sampleAccount(raw: string, via: AccountSource = "camera", id = raw): LinkedAccount {
  const parsed = parseContactLink(raw)!;
  return { ...parsed, id, addedAt: "2026-11-21T18:42:00.000Z", via };
}
export const sampleInstagram = sampleAccount("https://www.instagram.com/robin.sketches.demo?igsh=ZXhhbXBsZQ==&utm_source=qr", "camera", "acct-ig");
export const sampleWhatsApp = sampleAccount("https://wa.me/4915123456789", "camera", "acct-wa");
export const sampleSignal = sampleAccount("https://signal.me/#eu/ZXhhbXBsZS1vcGFxdWUtdXNlcm5hbWUtbGluaw", "camera", "acct-signal");
export const sampleTelegram = sampleAccount("https://t.me/robin_demo", "typed", "acct-tg");
export const sampleContact: SavedContact = {
  id: "contact-robin",
  name: "Robin Lee",
  email: "",
  phone: "+49 151 2345678",
  notes: "",
  accounts: [sampleInstagram, sampleSignal, sampleTelegram],
  addedAt: "2026-11-21T18:42:00.000Z",
  homeCities: ["Berlin, Germany", "Lisbon, Portugal"],
  meetingPlace: { date: "2025-06-14T16:30:00+02:00", name: "xHain Hack & Makespace", address: "Grünberger Straße 14", city: "Berlin", country: "Germany", latitude: 52.5132, longitude: 13.4537, source: "nearby" },
};
