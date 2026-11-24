import { backend } from "#lib/backend";
import SignalImport, { signalDate } from "#lib/components/SignalImport";
import { parseContactLink } from "#lib/contact-links";
import { demo, emptyDraft } from "#lib/demo";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import type { SignalContact } from "#lib/signal-import/types";
import { useStore } from "#lib/store";

function matchingKeys() {
  const phones = new Set<string>();
  const links = new Set<string>();
  const addPhone = (phone: string | undefined) => {
    if (phone) phones.add(phone.replace(/[^0-9]/g, ""));
  };
  for (const contact of demo.contacts) {
    addPhone(contact.phone);
    for (const account of contact.accounts ?? []) {
      addPhone(account.phone);
      if (account.platform === "signal") links.add(account.href ?? account.raw);
    }
  }
  return { phones, links };
}

function matches(contact: SignalContact, keys: ReturnType<typeof matchingKeys>) {
  return contact.phones.some((phone) => keys.phones.has(phone.slice(1))) ||
    contact.signalLinks.some((link) => keys.links.has(link));
}

async function save(contacts: SignalContact[]) {
  const local = backend();
  if (local.mode !== "fixtures") throw new Error("Local contacts required");
  const keys = matchingKeys();
  let added = 0;
  for (const contact of contacts) {
    if (matches(contact, keys)) continue;
    const date = signalDate(contact.lastContact);
    await local.contacts.save({
      ...emptyDraft(),
      name: contact.name,
      importSource: "signal",
      phone: contact.phones[0],
      notes: date ? `Last contact on Signal: ${date}` : "",
      accounts: contact.signalLinks.flatMap((link) => {
        const account = parseContactLink(link);
        return account ? [{ ...account, id: crypto.randomUUID(), addedAt: new Date().toISOString(), via: "typed" as const }] : [];
      }),
    });
    for (const phone of contact.phones) keys.phones.add(phone.slice(1));
    for (const link of contact.signalLinks) keys.links.add(link);
    added++;
  }
  return added;
}

export default function SignalImportPage() {
  useStore();
  const keys = matchingKeys();
  return (
    <div className="signal-import-shell">
      <SignalImport
        onClose={() => goto(sectionHref("add_contact", { query: { import: null } }))}
        onSave={save}
        alreadyAdded={(contact) => matches(contact, keys)}
      />
    </div>
  );
}
