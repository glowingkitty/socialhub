import { t } from "#lib/i18n";
import { backend } from "#lib/backend";
import SignalImport, { signalDate } from "#lib/components/SignalImport";
import { parseContactLink } from "#lib/contact-links";
import { addImportedContactAccounts, demo, emptyDraft } from "#lib/demo";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import type { ImportContact, ImportOutcome, Match } from "#lib/signal-import/types";
import { useStore } from "#lib/store";
import type { LinkedAccount, SavedContact } from "#lib/types";

function phoneKey(phone: string, countryCode: number) {
  const trimmed = phone.trim();
  if (!/^\+?[0-9(). -]+$/.test(trimmed)) return "";
  const digits = trimmed.replace(/[^0-9]/g, "");
  if (trimmed.startsWith("+")) return digits;
  if (digits.startsWith("00")) return digits.slice(2);
  if (countryCode && digits.startsWith("0")) return `${countryCode}${digits.slice(1)}`;
  return digits;
}

function contactIndex(countryCode: number) {
  const owners = new Map<string, SavedContact>();
  const linksByPlatform = { signal: new Set<string>(), telegram: new Set<string>() };

  function insert(contact: SavedContact) {
    function addPhone(phone?: string) {
      const key = phone && phoneKey(phone, countryCode);
      if (key && !owners.has(key)) owners.set(key, contact);
    }
    addPhone(contact.phone);
    for (const account of contact.accounts ?? []) {
      addPhone(account.phone);
      if (account.platform !== "signal" && account.platform !== "telegram") continue;
      const link = parseContactLink(account.href ?? account.raw);
      addPhone(link?.phone);
      if (link?.platform === account.platform && link.kind === "phone" && link.phone) {
        linksByPlatform[account.platform].add(phoneKey(link.phone, countryCode));
      }
    }
  }

  for (const contact of demo.contacts) insert(contact);

  function plan(contact: ImportContact) {
    const matches = contact.phones.map((phone) => owners.get(phoneKey(phone, countryCode)));
    const fallback = matches.find((owner) => owner !== undefined);
    if (!fallback) return { existing: false, updates: [] };
    const signal = "signalLinks" in contact;
    const platform = signal ? "signal" : "telegram";
    const links = signal ? contact.signalLinks : contact.telegramLinks;
    const updates = links.flatMap((link, index) => {
      const owner = matches[index] ?? fallback;
      return linksByPlatform[platform].has(phoneKey(contact.phones[index], countryCode)) ? [] : [{ owner, link }];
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

async function save(contacts: ImportContact[], countryCode: number): Promise<ImportOutcome> {
  const local = backend();
  if (local.mode !== "fixtures") throw new Error("Local contacts required");
  const index = contactIndex(countryCode);
  let created = 0;
  const updated = new Set<string>();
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
        updated.add(owner.id);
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
        notes: date ? t("addContact.importNote", { date }) : "",
        accounts: accountsFor(signal ? contact.signalLinks : contact.telegramLinks),
      });
      index.insert(saved);
      created++;
    }
  }
  return { created, updated: updated.size };
}

export default function SignalImportPage({ url }: { url: URL }) {
  useStore();
  const indexes = new Map<number, ReturnType<typeof contactIndex>>();
  const requested = url.searchParams.get("import");
  const initialSource = requested === "signal" || requested === "telegram" ? requested : undefined;
  return (
    <div className="signal-import-shell">
      <SignalImport
        key={requested}
        initialSource={initialSource}
        onClose={() => goto(sectionHref("add_contact", { query: { import: null } }))}
        onSave={save}
        match={(contact, countryCode) => {
          let index = indexes.get(countryCode);
          if (!index) {
            index = contactIndex(countryCode);
            indexes.set(countryCode, index);
          }
          return index.match(contact);
        }}
      />
    </div>
  );
}
