import { sampleInstagram } from "./contact-fixtures";
import { exampleAddress } from "./HomeAddressInput.preview";
const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const empty = { name: "", phone: "", homeCities: [], meetingPlace: null, homeAddress: null, homeCityPoints: {}, accounts: [] };
export default {
  initialDraft: empty,
  onAddPlatform: (platform: string) => action({ action: "add-platform", platform }),
  onSave: () => action("save"),
  onCancel: () => action("cancel"),
};
export const variants = {
  scanned: { initialDraft: { ...empty, accounts: [structuredClone(sampleInstagram)] }, focusName: true },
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
  editing: { editing: true, initialDraft: { ...empty, name: "Robin Lee", homeCities: ["Berlin, Germany", "Lisbon, Portugal"] } },
};
export const layout = "fill";
