import { useRef, useState, type FormEvent, type MouseEvent } from "react";
import { openContactChat, copyContactInvite, DEMO_INVITE_LINK } from "#lib/invite";
import { friendlyError } from "#lib/backend/errors";
import { backend, REAL_BACKEND } from "#lib/backend";
import { demo, draftFromContact, emptyDraft, notify, type ContactDraft } from "#lib/demo";
import { useStore } from "#lib/store";
import {
  linkedProfileId, MESSENGER_FIELDS, messengerCaption, messengerEntries, privateRecordFor, profileLinkAccount, withMessenger, withoutMessenger,
  type MessengerEntry, type MessengerField,
} from "#lib/private-messengers";
import { CatchUpNever } from "./CatchUpSettings";
import { contactKey } from "#lib/catch-up";
import PlatformIcon, { linkText, type IconPlatform } from "./PlatformIcon";
import { t, type PlainMessageKey } from "#lib/i18n";
import type { Person, SavedContact } from "#lib/types";
import "./PrivateMessengers.css";

interface Props {
  /** A SocialHub person: your additions live in your private record linked to their profile. */
  person?: Person;
  /** A saved contact: everything is that contact's own (private) fields. */
  contact?: SavedContact;
  /** What the person shared themselves (shown without a lock). */
  shared?: MessengerEntry[];
}

const icon = ({ field, profilePlatform }: MessengerEntry): IconPlatform =>
  profilePlatform ?? (field === "other" ? "link" : field);
const FIELD_LABELS: Partial<Record<MessengerField, PlainMessageKey>> = {
  phone: "addContact.fieldPhone",
  email: "addContact.fieldEmail",
  other: "addContact.fieldOther",
};
const PLACEHOLDERS: Partial<Record<MessengerField, PlainMessageKey>> = {
  signal: "addContact.placeholderUsernamePhoneLink",
  telegram: "addContact.placeholderUsernamePhoneLink",
  whatsapp: "addContact.placeholderInternationalPhone",
  instagram: "addContact.placeholderUsername",
};
const ERRORS: Record<string, PlainMessageKey> = {
  "Type a value first.": "addContact.errorValueFirst", // i18n-ignore
  "Type a phone number, e.g. +49 151 2345678.": "addContact.errorPhone", // i18n-ignore
  "Type an email address, e.g. name@example.org.": "addContact.errorEmail", // i18n-ignore
  "Paste a link that starts with https://.": "addContact.errorHttps", // i18n-ignore
};
/** A messenger field's name in the UI language (brand names stay). Also for OwnSharedProfile. */
export function messengerFieldLabel(field: MessengerField): string {
  const key = FIELD_LABELS[field];
  return key ? t(key) : MESSENGER_FIELDS.find(({ id }) => id === field)!.label;
}
export function messengerPlaceholder(field: MessengerField): string {
  const key = PLACEHOLDERS[field];
  return key ? t(key) : MESSENGER_FIELDS.find(({ id }) => id === field)!.placeholder;
}
/** The caption under an entry: the profile's platform, a link's host, or the field name. */
export function messengerCaptionText(entry: MessengerEntry): string {
  const caption = messengerCaption(entry);
  if (entry.profilePlatform || (entry.field === "other" && entry.href && caption !== "Link")) return caption; // i18n-ignore
  return caption === "Link" ? t("addContact.platformLink") : messengerFieldLabel(entry.field); // i18n-ignore
}
/** `withMessenger` errors (and the link parser's typing errors) in the UI language. */
export function messengerErrorText(error: string): string {
  const key = ERRORS[error];
  return key ? t(key) : linkText(error);
}
const fieldLabel = messengerFieldLabel;
const openLabel = (entry: MessengerEntry) =>
  entry.field === "phone" ? t("addContact.a11yCall", { value: entry.value }) : entry.field === "email" ? t("addContact.a11yEmail", { value: entry.value })
  : entry.field === "other" && !entry.profilePlatform ? t("addContact.a11yOpen", { value: entry.value }) : t("addContact.a11yOpenOn", { platform: messengerCaptionText(entry), value: entry.value });

export default function PrivateMessengers({ person, contact, shared = [] }: Props) {
  useStore();
  const record = contact ?? (person ? privateRecordFor(person.id, demo.contacts) : undefined);
  const name = (contact?.name || person?.name || "").split(" ")[0];
  const own = messengerEntries(record);
  const known = new Set(own.map((entry) => `${entry.field}:${entry.value}`));
  const entries = [...shared.filter((entry) => !known.has(`${entry.field}:${entry.value}`)), ...own];
  const imported = !!record && (record.imported ?? (!!record.importSource || !!record.notMet));
  const invites = backend().invites;
  const canInvite = !!contact && imported && !linkedProfileId(contact)
    && !contact.accounts?.some((account) => account.kind === "socialhub-peer")
    && (!REAL_BACKEND || !!invites?.available());
  const phone = record?.phone?.trim().replace(/[ ().-]/g, "").replace(/^00/, "+") ?? "";
  const international = /^\+[1-9]\d{6,14}$/.test(phone);
  const extraChats = [
    { field: "whatsapp", href: international ? `https://wa.me/${phone.slice(1)}` : "" },
    { field: "signal", href: international ? `https://signal.me/#p/${phone}` : "" },
    { field: "sms", href: /^\+?\d{5,15}$/.test(phone) ? `sms:${phone}` : "" },
  ] as const;
  const editable = own.filter((entry) => !entry.shared);
  const inviteBusy = useRef(false);
  const [options, setOptions] = useState(false);

  function openChat(event: MouseEvent<HTMLAnchorElement>, href: string) {
    if (!canInvite || !contact || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    if (inviteBusy.current) return;
    inviteBusy.current = true;
    const message = (invites?.contactLink?.(contact.id) ?? Promise.resolve(DEMO_INVITE_LINK))
      .then((link) => `${t("invites.messageNoName")} ${link}`);
    const copy = copyContactInvite(message);
    void Promise.allSettled([copy, message]).then(([copied, prepared]) => {
      notify(prepared.status === "rejected" ? t("invites.linkFailed")
        : copied.status === "fulfilled" ? t("invites.copied") : t("invites.copyFailed"));
      openContactChat(href);
    }).finally(() => { inviteBusy.current = false; });
  }

  async function revokeInvite() {
    if (!contact || !invites?.revokeContact || inviteBusy.current) return;
    inviteBusy.current = true;
    setOptions(false);
    try {
      await invites.revokeContact(contact.id);
      notify(t("invites.revoked"));
    } catch (failure) {
      notify(friendlyError(failure, t("invites.revokeFailed")));
    } finally {
      inviteBusy.current = false;
    }
  }
  const [form, setForm] = useState<{ field: MessengerField; value: string; replacing?: string } | null>(null);
  const [editing, setEditing] = useState(false);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  function baseDraft(): ContactDraft {
    if (record) return draftFromContact(record);
    return { ...emptyDraft(), name: person!.name, accounts: [profileLinkAccount(person!.id)] };
  }
  async function store(draft: ContactDraft) {
    setBusy(true);
    try {
      const empty = !messengerEntries({ accounts: draft.accounts, phone: draft.phone, email: draft.email ?? "" }).length;
      // A private record for a SocialHub person that holds nothing any more is removed.
      if (!contact && record && empty) await backend().contacts.remove(record.id);
      else await backend().contacts.save(draft, record?.id);
      return true;
    } catch (failure) {
      notify((failure as Error).message);
      return false;
    } finally {
      setBusy(false);
    }
  }
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!form || busy) return;
    const next = withMessenger(baseDraft(), form.field, form.value, form.replacing);
    if ("error" in next) {
      setError(messengerErrorText(next.error));
      return;
    }
    if (await store(next)) {
      setForm(null);
      setError("");
      notify(form.field === "phone" ? t("addContact.savedPrivatePhone") : form.field === "email" ? t("addContact.savedPrivateEmail")
        : form.field === "other" ? t("addContact.savedPrivateOther") : t("addContact.savedPrivateAccount", { platform: fieldLabel(form.field) }));
    }
  }
  async function remove(entry: MessengerEntry) {
    if (busy) return;
    if (await store(withoutMessenger(baseDraft(), entry.id))) notify(t("addContact.fieldRemoved", { field: fieldLabel(entry.field) }));
  }

  async function copySignalUsername(value: string) {
    try {
      await navigator.clipboard.writeText(value);
      notify(t("addContact.signalUsernameCopied"));
    } catch {
      notify(t("addContact.signalUsernameCopyFailed"));
    }
  }

  return (
    <section className="about-messengers" aria-label={name ? t("addContact.waysToReach", { name }) : t("addContact.waysToReachThem")} data-component="PrivateMessengers">
      <h2 className="messenger-heading" data-component="PrivateMessengers">{name ? t("addContact.waysToReach", { name }) : t("addContact.waysToReachThem")}</h2>
      <ul className="messenger-circles" data-component="PrivateMessengers">
        {entries.map((entry) => {
          const mine = !entry.shared;
          const href = entry.href ?? (imported ? extraChats.find((target) => target.field === entry.field)?.href : undefined);
          return (
            <li key={entry.id} data-field={entry.field} data-private={mine || undefined} data-component="PrivateMessengers">
              {editing && mine ? (
                <button type="button" className="messenger-circle" aria-label={t("addContact.a11yEditField", { field: fieldLabel(entry.field), value: entry.value })}
                  onClick={() => { setError(""); setForm({ field: entry.field, value: entry.profilePlatform || entry.field === "signal" ? entry.href ?? entry.value : entry.value, replacing: entry.id }); }} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </button>
              ) : href ? (
                <a href={href} target={href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
                  onClick={(entry.field === "whatsapp" || entry.field === "signal") ? (event) => openChat(event, href) : undefined}
                  aria-label={openLabel(entry)} title={entry.value} className="messenger-circle" data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </a>
              ) : entry.field === "signal" ? (
                <button type="button" className="messenger-circle" aria-label={t("addContact.a11yCopySignal", { value: entry.value })}
                  title={entry.value} onClick={() => void copySignalUsername(entry.value)} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </button>
              ) : (
                <span className="messenger-circle" role="img" aria-label={t("addContact.a11yFieldValue", { field: fieldLabel(entry.field), value: entry.value })} title={linkText(entry.note) ?? entry.value} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </span>
              )}
              {editing && mine ? (
                <button type="button" className="remove-badge" aria-label={t("addContact.a11yRemoveField", { field: fieldLabel(entry.field), value: entry.value })}
                  disabled={busy} onClick={() => void remove(entry)} data-component="PrivateMessengers">×</button>
              ) : null}
              <small data-component="PrivateMessengers">{messengerCaptionText(entry)}</small>
            </li>
          );
        })}
        {imported && !editing ? extraChats.filter(({ field, href }) =>
          href && !entries.some((entry) => entry.field === field)
        ).map(({ field, href }) => (
          <li key={field} data-field={field} data-private data-component="PrivateMessengers">
            <a href={href} target={href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
              aria-label={field === "sms" ? t("invites.sms") : fieldLabel(field)}
              onClick={(event) => openChat(event, href)} className="messenger-circle">
              <PlatformIcon platform={field} />
            </a>
            <small>{field === "sms" ? t("invites.sms") : fieldLabel(field)}</small>
          </li>
        )) : null}
        <li data-component="PrivateMessengers">
          <button type="button" className="messenger-circle add-circle" aria-label={name ? t("addContact.a11yAddWay", { name }) : t("addContact.a11yAddWayThem")} aria-expanded={!!form && !form.replacing}
            onClick={() => { setError(""); setEditing(false); setForm(form && !form.replacing ? null : { field: "signal", value: "" }); }} data-component="PrivateMessengers">
            <span aria-hidden="true">+</span>
          </button>
          <small data-component="PrivateMessengers">{t("common.add")}</small>
        </li>
      </ul>
      {editable.length ? (
        <button type="button" className="edit-toggle" aria-pressed={editing} onClick={() => { setEditing(!editing); setForm(null); }} data-component="PrivateMessengers">
          {editing ? t("common.done") : t("common.edit")}
        </button>
      ) : null}
      {canInvite && invites?.revokeContact ? (
        <div className="contact-invite-options">
          <button type="button" className="edit-toggle" data-component="PrivateMessengers" aria-label={t("invites.options")} aria-expanded={options}
            onClick={() => setOptions(!options)}>…</button>
          {options ? <button type="button" className="edit-toggle" data-component="PrivateMessengers" onClick={() => void revokeInvite()}>{t("invites.revoke")}</button> : null}
        </div>
      ) : null}
      {form ? (
        <form className="private-form" onSubmit={(event) => void submit(event)} data-component="PrivateMessengers">
          <label data-component="PrivateMessengers">
            <span>{t("addContact.fieldType")}</span>
            <select value={form.field} disabled={!!form.replacing}
              onChange={(event) => { setError(""); setForm({ ...form, field: event.target.value as MessengerField }); }}>
              {MESSENGER_FIELDS.map(({ id }) => <option key={id} value={id}>{fieldLabel(id)}</option>)}
            </select>
          </label>
          <label data-component="PrivateMessengers">
            <span>{fieldLabel(form.field)}</span>
            <input value={form.value} autoFocus autoComplete="off" inputMode={form.field === "phone" || form.field === "whatsapp" ? "tel" : form.field === "email" ? "email" : "text"}
              placeholder={messengerPlaceholder(form.field)}
              aria-invalid={!!error || undefined} aria-describedby={error ? "private-messenger-error" : undefined}
              onChange={(event) => { setError(""); setForm({ ...form, value: event.target.value }); }} />
          </label>
          {error ? <p id="private-messenger-error" role="alert" className="private-error" data-component="PrivateMessengers">{error}</p> : null}
          <div className="private-form-actions" data-component="PrivateMessengers">
            <button type="button" className="button" onClick={() => { setForm(null); setError(""); }}>{t("common.cancel")}</button>
            <button type="submit" className="button primary" disabled={busy}>{t("common.save")}</button>
          </div>
        </form>
      ) : null}
      {contact || person ? <CatchUpNever id={contact ? contactKey(contact.id) : person!.id} /> : null}
    </section>
  );
}
