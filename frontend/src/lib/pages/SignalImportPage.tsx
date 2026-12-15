import { t } from "#lib/i18n";
import { backend } from "#lib/backend";
import SignalImport, { signalDate } from "#lib/components/SignalImport";
import { parseContactLink } from "#lib/contact-links";
import { addImportedContactAccounts, demo, draftFromContact, emptyDraft } from "#lib/demo";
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
  const owners = new Map<string, SavedContact | null>();
  const linksByPlatform = { signal: new Set<string>(), telegram: new Set<string>() };

  function insert(contact: SavedContact) {
    function addPhone(phone?: string) {
      const key = phone && phoneKey(phone, countryCode);
      if (!key) return;
      const owner = owners.get(key);
      if (owner === undefined) owners.set(key, contact);
      else if (owner?.id !== contact.id) owners.set(key, null);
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
    const matched = matches.filter((owner): owner is SavedContact => !!owner);
    if ("addressBook" in contact) return { existing: matched.length > 0, conflict: matches.includes(null), updates: [] };
    const signal = "signalLinks" in contact;
    const platform = signal ? "signal" : "telegram";
    const links = signal ? contact.signalLinks : contact.telegramLinks;
    const present = contact.phones.map((phone) => linksByPlatform[platform].has(phoneKey(phone, countryCode)));
    if (links.length && present.every(Boolean)) return { existing: true, conflict: false, updates: [] };
    const conflict = matches.includes(null) || new Set(matched.map((owner) => owner.id)).size > 1;
    const fallback = matched[0];
    if (conflict || !fallback) return { existing: false, conflict, updates: [] };
    const updates = links.flatMap((link, index) => {
      const owner = matches[index] ?? fallback;
      return present[index] ? [] : [{ owner, link }];
    });
    return { existing: true, conflict: false, updates };
  }

  function match(contact: ImportContact): Match {
    const { existing, conflict, updates } = plan(contact);
    return conflict ? "conflict" : !existing ? "new" : updates.length ? "add-link" : "already-added";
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
  const index = contactIndex(countryCode);
  let created = 0;
  const updated = new Set<string>();
  for (const contact of contacts) {
    const { existing, conflict, updates } = index.plan(contact);
    if (conflict) continue;
    if (existing) {
      if (!updates.length) continue;
      const byOwner = new Map<SavedContact, string[]>();
      for (const { owner, link } of updates) {
        const links = byOwner.get(owner) ?? [];
        links.push(link);
        byOwner.set(owner, links);
      }
      for (const [owner, links] of byOwner) {
        const accounts = accountsFor(links);
        if (!accounts.length) continue;
        if (local.mode === "fixtures") {
          addImportedContactAccounts(owner, accounts);
          index.insert(owner);
        } else {
          const draft = draftFromContact(owner);
          draft.accounts.push(...accounts);
          if (!draft.phone) draft.phone = accounts[0].phone ?? "";
          index.insert(await local.contacts.importLocal(draft, owner.id));
        }
        updated.add(owner.id);
      }
    } else {
      const signal = "signalLinks" in contact;
      const telegram = "telegramLinks" in contact;
      const date = signal ? signalDate(contact.lastContact) : "";
      const saved = await local.contacts.importLocal({
        ...emptyDraft(),
        name: contact.name,
        importSource: signal ? "signal" : telegram ? "telegram" : "addressBook",
        phone: contact.phones[0],
        notes: date ? t("addContact.importNote", { date }) : "",
        accounts: accountsFor(signal ? contact.signalLinks : telegram ? contact.telegramLinks : []),
      });
      index.insert(saved);
      created++;
    }
  }
  return { created, updated: updated.size };
}

export function ContactImportFlow({
  initialSource,
  onboarding,
  onClose,
}: Pick<import("#lib/components/SignalImport").SignalImportProps, "initialSource" | "onboarding" | "onClose">) {
  useStore();
  const indexes = new Map<number, ReturnType<typeof contactIndex>>();
  return <SignalImport
    initialSource={initialSource}
    onboarding={onboarding}
    onClose={onClose}
    onSave={save}
    match={(contact, countryCode) => {
      let index = indexes.get(countryCode);
      if (!index) {
        index = contactIndex(countryCode);
        indexes.set(countryCode, index);
      }
      return index.match(contact);
    }}
  />;
}

export default function SignalImportPage({ url }: { url: URL }) {
  const requested = url.searchParams.get("import");
  const initialSource = requested === "signal" || requested === "telegram" ? requested : undefined;
  const returnToPeople = url.searchParams.get("from") === "people";
  return (
    <div className="signal-import-shell">
      <ContactImportFlow
        key={requested}
        initialSource={initialSource}
        onClose={() => goto(sectionHref(returnToPeople ? "people" : "add_contact", { query: { import: null, from: null } }))}
      />
    </div>
  );
}
