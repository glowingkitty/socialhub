import { sampleContact, sampleWhatsApp } from "./contact-fixtures";
import { exampleAddress } from "./HomeAddressInput.preview";
import { variants as formStates } from "./ContactForm.preview";
const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default {
  contact: structuredClone(sampleContact),
  onBack: () => action("back"),
  onEdit: () => action("edit"),
  onDelete: () => action("delete"),
};
export const variants = {
  linkedin: { contact: { ...structuredClone(sampleContact), accounts: formStates.linkedin.initialDraft.accounts } },
  mastodon: { contact: { ...structuredClone(sampleContact), accounts: formStates.mastodon.initialDraft.accounts } },
  minimal: { contact: { ...structuredClone(sampleContact), name: "", phone: "", homeCities: [], meetingPlace: null, accounts: [structuredClone(sampleWhatsApp)] } },
  address: { contact: { ...structuredClone(sampleContact), homeAddress: exampleAddress } },
  typedPlace: { contact: { ...structuredClone(sampleContact), meetingPlace: { name: "Drawing circle at the library", source: "typed" } } },
};
export const layout = "fill";
