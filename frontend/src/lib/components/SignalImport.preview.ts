import type { SignalImportProps } from "./SignalImport";

const props: SignalImportProps = {
  onClose: () => {},
  onSave: async (contacts) => contacts.length,
  alreadyAdded: (contact) => contact.name === "Iona Fable",
};
export default props;
export const variants = {
  review: {
    initialResult: {
      contacts: [
        { name: "Juniper Vale", phones: ["+12025550101"], signalLinks: ["https://signal.me/#p/+12025550101"], lastContact: 1733486400000 },
        { name: "Iona Fable", phones: ["+12025550103"], signalLinks: ["https://signal.me/#p/+12025550103"], lastContact: null },
      ],
      counts: { contacts: 2, ignoredRecipients: 1, missingNameOrPhone: 0, recipients: 4, skippedLines: 0, withoutDirectChat: 1 },
    },
  },
};
