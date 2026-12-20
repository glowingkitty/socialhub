import { sampleInstagram } from "./contact-fixtures";
import { exampleAddress } from "./HomeAddressInput.preview";
import { parseContactLink } from "#lib/contact-links";
import type { LinkedAccount } from "#lib/types";
const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const empty = { name: "", phone: "", homeCities: [], meetingPlace: null, homeAddress: null, homeCityPoints: {}, accounts: [] };
const scannedProfile = (raw: string, id: string): LinkedAccount => ({
  ...parseContactLink(raw)!, id, addedAt: "2026-12-03T00:00:00.000Z", via: "camera",
});
export default {
  initialDraft: empty,
  onAddPlatform: (platform: string) => action({ action: "add-platform", platform }),
  onSave: () => action("save"),
  onCancel: () => action("cancel"),
};
export const variants = {
  scanned: { initialDraft: { ...empty, accounts: [structuredClone(sampleInstagram)] }, focusName: true },
  linkedin: {
    initialDraft: {
      ...empty,
      accounts: [scannedProfile("https://www.linkedin.com/in/socialhub-example/?fromQR=1", "linkedin-preview")],
    },
    focusName: true,
  },
  mastodon: {
    initialDraft: { ...empty, accounts: [scannedProfile("https://social.example.org/@robin", "mastodon-preview")] },
    focusName: true,
  },
  filled: {
    initialDraft: {
      ...empty,
      name: "Robin Lee",
      phone: "+49 151 2345678",
      homeCities: ["Berlin, Germany"],
      homeAddress: exampleAddress,
      meetingPlace: { name: "xHain Hack & Makespace", city: "Berlin", country: "Germany", latitude: 52.5132, longitude: 13.4537, source: "nearby" },
      accounts: [structuredClone(sampleInstagram)],
    },
  },
  editing: {
    editing: true,
    contactId: "contact-robin",
    initialDraft: {
      ...empty,
      name: "Robin Lee",
      phone: "+49 151 2345678",
      notes: "Met at the open evening. Likes plotters and bad puns.",
      birthday: { m: 6, d: 14 },
      homeCities: ["Berlin, Germany"],
      homeAddress: exampleAddress,
      meetingPlace: { name: "xHain Hack & Makespace", city: "Berlin", country: "Germany", latitude: 52.5132, longitude: 13.4537, source: "nearby" },
      accounts: [structuredClone(sampleInstagram)],
    },
  },
  yearOnly: { initialDraft: { ...empty, name: "Robin Lee", meetingPlace: { name: "xHain Hack & Makespace", date: "2024", source: "search" } } },
  monthAndYear: { initialDraft: { ...empty, name: "Robin Lee", meetingPlace: { name: "xHain Hack & Makespace", date: "2024-06", source: "search" } } },
  editingCities: { editing: true, initialDraft: { ...empty, name: "Robin Lee", homeCities: ["Berlin, Germany", "Lisbon, Portugal"] } },
};
export const layout = "fill";
