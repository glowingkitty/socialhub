import { backend } from "#lib/backend";
import SignalImport, { signalDate } from "#lib/components/SignalImport";
import { parseContactLink } from "#lib/contact-links";
import { addImportedContactAccounts, demo, emptyDraft } from "#lib/demo";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import type { ImportContact, Match } from "#lib/signal-import/types";
import { useStore } from "#lib/store";
import type { LinkedAccount, SavedContact } from "#lib/types";

function digits(phone: string) {
  return phone.replace(/[^0-9]/g, "");
}

function contactIndex() {
  const owners = new Map<string, SavedContact>();
  const telegram = new Map<string, Set<string>>();

  function insert(contact: SavedContact) {
    function addPhone(phone?: string) {
      const key = phone && digits(phone);
      if (key && !owners.has(key)) owners.set(key, contact);
    }
    addPhone(contact.phone);
    const links = new Set<string>();
    for (const account of contact.accounts ?? []) {
      addPhone(account.phone);
      if (account.platform !== "signal" && account.platform !== "telegram") continue;
      const link = parseContactLink(account.href ?? account.raw);
      addPhone(link?.phone);
      if (account.platform === "telegram") {
        const number = link?.phone ?? account.phone;
        if (number) links.add(digits(number));
      }
    }
    telegram.set(contact.id, links);
  }

  for (const contact of demo.contacts) insert(contact);

  function plan(contact: ImportContact) {
    const matches = contact.phones.map((phone) => owners.get(digits(phone)));
    const fallback = matches.find((owner) => owner !== undefined);
    if (!fallback || "signalLinks" in contact) return { existing: !!fallback, updates: [] };
    const updates = contact.telegramLinks.flatMap((link, index) => {
      const owner = matches[index] ?? fallback;
      return telegram.get(owner.id)?.has(digits(contact.phones[index])) ? [] : [{ owner, link }];
    });
    return { existing: true, updates };
  }

  function match(contact: ImportContact): Match {
    const { existing, updates } = plan(contact);
    return !existing ? "new" : updates.length ? "add-link" : "already-added";
  }

  return { insert, plan, match };
}

function accountsFor(links: string[]): LinkedAccount[] {
  return links.flatMap((link) => {
    const account = parseContactLink(link);
    return account ? [{ ...account, id: crypto.randomUUID(), addedAt: new Date().toISOString(), via: "typed" as const }] : [];
  });
}

async function save(contacts: ImportContact[]) {
  const local = backend();
  if (local.mode !== "fixtures") throw new Error("Local contacts required");
  const index = contactIndex();
  let imported = 0;
  for (const contact of contacts) {
    const { existing, updates } = index.plan(contact);
    if (existing) {
      if (!updates.length) continue;
      const byOwner = new Map<SavedContact, string[]>();
      for (const { owner, link } of updates) {
        const links = byOwner.get(owner) ?? [];
        links.push(link);
        byOwner.set(owner, links);
      }
      for (const [owner, links] of byOwner) {
        addImportedContactAccounts(owner, accountsFor(links));
        index.insert(owner);
      }
    } else {
      const signal = "signalLinks" in contact;
      const date = signal ? signalDate(contact.lastContact) : "";
      const saved = await local.contacts.save({
        ...emptyDraft(),
        name: contact.name,
        importSource: signal ? "signal" : "telegram",
        phone: contact.phones[0],
        notes: date ? `Last contact on Signal: ${date}` : "",
        accounts: accountsFor(signal ? contact.signalLinks : contact.telegramLinks),
      });
      index.insert(saved);
    }
    imported++;
  }
  return imported;
}

export default function SignalImportPage({ url }: { url: URL }) {
  useStore();
  const index = contactIndex();
  const requested = url.searchParams.get("import");
  const initialSource = requested === "signal" || requested === "telegram" ? requested : undefined;
  return (
    <div className="signal-import-shell">
      <SignalImport
        key={requested}
        initialSource={initialSource}
        onClose={() => goto(sectionHref("add_contact", { query: { import: null } }))}
        onSave={save}
        match={index.match}
      />
    </div>
  );
}
