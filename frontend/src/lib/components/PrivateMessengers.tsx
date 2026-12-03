import { useState, type FormEvent } from "react";
import { backend } from "#lib/backend";
import { demo, draftFromContact, emptyDraft, notify, type ContactDraft } from "#lib/demo";
import { useStore } from "#lib/store";
import {
  MESSENGER_FIELDS, messengerCaption, messengerEntries, privateRecordFor, profileLinkAccount, withMessenger, withoutMessenger,
  type MessengerEntry, type MessengerField,
} from "#lib/private-messengers";
import PlatformIcon, { type IconPlatform } from "./PlatformIcon";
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
  profilePlatform ?? (field === "email" || field === "other" ? "link" : field);
const fieldLabel = (field: MessengerField) => MESSENGER_FIELDS.find(({ id }) => id === field)!.label;
const openLabel = (entry: MessengerEntry) =>
  entry.field === "phone" ? `Call ${entry.value}` : entry.field === "email" ? `Email ${entry.value}`
  : entry.field === "other" && !entry.profilePlatform ? `Open ${entry.value}` : `Open ${messengerCaption(entry)} ${entry.value}`;

export default function PrivateMessengers({ person, contact, shared = [] }: Props) {
  useStore();
  const record = contact ?? (person ? privateRecordFor(person.id, demo.contacts) : undefined);
  const name = (contact?.name || person?.name || "").split(" ")[0] || "them";
  const own = messengerEntries(record);
  const known = new Set(own.map((entry) => `${entry.field}:${entry.value}`));
  const entries = [...shared.filter((entry) => !known.has(`${entry.field}:${entry.value}`)), ...own];
  const editable = own.filter((entry) => !entry.shared);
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
      setError(next.error);
      return;
    }
    if (await store(next)) {
      setForm(null);
      setError("");
      notify(`Saved. Only you can see this ${["phone", "email", "other"].includes(form.field) ? fieldLabel(form.field).toLocaleLowerCase("en") : fieldLabel(form.field)}.`);
    }
  }
  async function remove(entry: MessengerEntry) {
    if (busy) return;
    if (await store(withoutMessenger(baseDraft(), entry.id))) notify(`${fieldLabel(entry.field)} removed.`);
  }

  async function copySignalUsername(value: string) {
    try {
      await navigator.clipboard.writeText(value);
      notify("Signal username copied.");
    } catch {
      notify("Couldn’t copy the Signal username.");
    }
  }

  return (
    <section className="about-messengers" aria-label={`Ways to reach ${name}`} data-component="PrivateMessengers">
      <h2 className="messenger-heading" data-component="PrivateMessengers">Ways to reach {name}</h2>
      <ul className="messenger-circles" data-component="PrivateMessengers">
        {entries.map((entry) => {
          const mine = !entry.shared;
          return (
            <li key={entry.id} data-field={entry.field} data-private={mine || undefined} data-component="PrivateMessengers">
              {editing && mine ? (
                <button type="button" className="messenger-circle" aria-label={`Edit ${fieldLabel(entry.field)} ${entry.value}`}
                  onClick={() => { setError(""); setForm({ field: entry.field, value: entry.profilePlatform || entry.field === "signal" ? entry.href ?? entry.value : entry.value, replacing: entry.id }); }} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </button>
              ) : entry.href ? (
                <a href={entry.href} target={entry.href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
                  aria-label={openLabel(entry)} title={entry.value} className="messenger-circle" data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </a>
              ) : entry.field === "signal" ? (
                <button type="button" className="messenger-circle" aria-label={`Copy Signal username ${entry.value}`}
                  title={entry.value} onClick={() => void copySignalUsername(entry.value)} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </button>
              ) : (
                <span className="messenger-circle" role="img" aria-label={`${fieldLabel(entry.field)} ${entry.value}`} title={entry.note ?? entry.value} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry)} />
                </span>
              )}
              {editing && mine ? (
                <button type="button" className="remove-badge" aria-label={`Remove ${fieldLabel(entry.field)} ${entry.value}`}
                  disabled={busy} onClick={() => void remove(entry)} data-component="PrivateMessengers">×</button>
              ) : null}
              <small data-component="PrivateMessengers">{messengerCaption(entry)}</small>
              {entry.field === "signal" && !entry.href &&
                <small className="messenger-username" data-component="PrivateMessengers">{entry.value}</small>}
            </li>
          );
        })}
        <li data-component="PrivateMessengers">
          <button type="button" className="messenger-circle add-circle" aria-label={`Add a way to reach ${name}`} aria-expanded={!!form && !form.replacing}
            onClick={() => { setError(""); setEditing(false); setForm(form && !form.replacing ? null : { field: "signal", value: "" }); }} data-component="PrivateMessengers">
            <span aria-hidden="true">+</span>
          </button>
          <small data-component="PrivateMessengers">Add</small>
        </li>
      </ul>
      {editable.length ? (
        <button type="button" className="edit-toggle" aria-pressed={editing} onClick={() => { setEditing(!editing); setForm(null); }} data-component="PrivateMessengers">
          {editing ? "Done" : "Edit"}
        </button>
      ) : null}
      {form ? (
        <form className="private-form" onSubmit={(event) => void submit(event)} data-component="PrivateMessengers">
          <label data-component="PrivateMessengers">
            <span>Type</span>
            <select value={form.field} disabled={!!form.replacing}
              onChange={(event) => { setError(""); setForm({ ...form, field: event.target.value as MessengerField }); }}>
              {MESSENGER_FIELDS.map(({ id, label }) => <option key={id} value={id}>{label}</option>)}
            </select>
          </label>
          <label data-component="PrivateMessengers">
            <span>{fieldLabel(form.field)}</span>
            <input value={form.value} autoFocus autoComplete="off" inputMode={form.field === "phone" || form.field === "whatsapp" ? "tel" : form.field === "email" ? "email" : "text"}
              placeholder={MESSENGER_FIELDS.find(({ id }) => id === form.field)!.placeholder}
              aria-invalid={!!error || undefined} aria-describedby={error ? "private-messenger-error" : undefined}
              onChange={(event) => { setError(""); setForm({ ...form, value: event.target.value }); }} />
          </label>
          {error ? <p id="private-messenger-error" role="alert" className="private-error" data-component="PrivateMessengers">{error}</p> : null}
          <div className="private-form-actions" data-component="PrivateMessengers">
            <button type="button" className="button" onClick={() => { setForm(null); setError(""); }}>Cancel</button>
            <button type="submit" className="button primary" disabled={busy}>Save</button>
          </div>
        </form>
      ) : null}
    </section>
  );
}
