import type { SignalImportProps } from "./SignalImport";

const props: SignalImportProps = {
  onClose: () => {},
  onSave: async (contacts) => {
    const updated = contacts.filter((contact) => contact.name === "Juniper Vale" && "telegramLinks" in contact).length;
    return { created: contacts.length - updated, updated };
  },
  match: (contact) => contact.name === "Iona Fable" ? "already-added" : contact.name === "Juniper Vale" && "telegramLinks" in contact ? "add-link" : "new",
};
export default props;
export const variants = {
  review: {
    initialSource: "signal",
    initialResult: {
      contacts: [
        { name: "Juniper Vale", phones: ["+12025550101"], signalLinks: ["https://signal.me/#p/+12025550101"], lastContact: 1733486400000 },
        { name: "Iona Fable", phones: ["+12025550103"], signalLinks: ["https://signal.me/#p/+12025550103"], lastContact: null },
      ],
      counts: { contacts: 2, ignoredRecipients: 1, missingNameOrPhone: 0, recipients: 4, skippedLines: 0, withoutDirectChat: 1 },
    },
  },
  telegramReview: {
    initialSource: "telegram",
    initialResult: {
      contacts: [
        { name: "Juniper Vale", phones: ["+12025550101", "+12025550104"], telegramLinks: ["https://t.me/+12025550101", "https://t.me/+12025550104"] },
        { name: "Iona Fable", phones: ["+12025550103"], telegramLinks: ["https://t.me/+12025550103"] },
      ],
      counts: { contacts: 2, noPhone: 1, invalidPhone: 1, missingName: 0 },
    },
  },
} satisfies Record<string, Partial<SignalImportProps>>;
