import { useState, type FormEvent } from "react";
import { backend } from "#lib/backend";
import { demo, draftFromContact, emptyDraft, notify, type ContactDraft } from "#lib/demo";
import { useStore } from "#lib/store";
import {
  MESSENGER_FIELDS, messengerEntries, privateRecordFor, profileLinkAccount, withMessenger, withoutMessenger,
  type MessengerEntry, type MessengerField,
} from "#lib/private-messengers";
import PlatformIcon, { type IconPlatform } from "./PlatformIcon";
import type { Person, SavedContact } from "#lib/types";
import "./PrivateMessengers.css";

interface Props {
  /** A SocialHub person: entries live in your private record linked to their profile. */
  person?: Person;
  /** A saved contact: entries are that contact's own (private) fields. */
  contact?: SavedContact;
}

const icon = (field: MessengerField): IconPlatform =>
  field === "phone" ? "phone" : field === "email" || field === "other" ? "link" : field;
const fieldLabel = (field: MessengerField) => MESSENGER_FIELDS.find(({ id }) => id === field)!.label;
const openLabel = (entry: MessengerEntry) =>
  entry.field === "phone" ? `Call ${entry.value}` : entry.field === "email" ? `Email ${entry.value}`
  : entry.field === "other" ? `Open ${entry.value}` : `Open ${fieldLabel(entry.field)} ${entry.value}`;

function LockIcon() {
  return (
    <svg width="14" height="14" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
      <rect x="5" y="11" width="14" height="10" rx="2" />
      <path d="M8 11V8a4 4 0 0 1 8 0v3" />
    </svg>
  );
}

/**
 * "Only visible to you": add, change and remove how you reach someone (lib/private-messengers.ts).
 * Never shared with them or anyone else; kept apart from what they shared themselves.
 */
export default function PrivateMessengers({ person, contact }: Props) {
  useStore();
  const record = contact ?? (person ? privateRecordFor(person.id, demo.contacts) : undefined);
  const name = (contact?.name || person?.name || "").split(" ")[0] || "them";
  const entries = messengerEntries(record);
  const [editing, setEditing] = useState<{ field: MessengerField; value: string; replacing?: string } | null>(null);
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
    if (!editing || busy) return;
    const next = withMessenger(baseDraft(), editing.field, editing.value, editing.replacing);
    if ("error" in next) {
      setError(next.error);
      return;
    }
    if (await store(next)) {
      setEditing(null);
      setError("");
      notify(`Saved. Only you can see ${name}’s ${editing.field === "phone" || editing.field === "email" || editing.field === "other" ? fieldLabel(editing.field).toLocaleLowerCase("en") : fieldLabel(editing.field)}.`);
    }
  }
  async function remove(entry: MessengerEntry) {
    if (busy) return;
    if (await store(withoutMessenger(baseDraft(), entry.id))) notify(`${fieldLabel(entry.field)} removed.`);
  }

  return (
    <section className="profile-card-box private-messengers" aria-labelledby="private-messengers-title" data-component="PrivateMessengers">
      <h2 id="private-messengers-title" data-component="PrivateMessengers">
        {contact ? "You can contact me via" : `Your ways to reach ${name}`}
      </h2>
      <p className="private-hint" data-component="PrivateMessengers">
        <LockIcon />
        <span>Only visible to you. Never shared with {name} or anyone else.</span>
      </p>
      {entries.length ? (
        <ul className="private-list" aria-label="Only visible to you" data-component="PrivateMessengers">
          {entries.map((entry) => (
            <li key={entry.id} data-field={entry.field} data-component="PrivateMessengers">
              {entry.href ? (
                <a href={entry.href} target={entry.href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
                  aria-label={openLabel(entry)} className="private-open" data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry.field)} />
                </a>
              ) : (
                <span className="private-open" aria-hidden="true" data-component="PrivateMessengers"><PlatformIcon platform={icon(entry.field)} /></span>
              )}
              <span className="private-value" data-component="PrivateMessengers">
                <small>{fieldLabel(entry.field)}</small>
                {entry.value}
                {entry.note ? <small className="private-note">{entry.note}</small> : null}
              </span>
              <button type="button" className="private-action" aria-label={`Edit ${fieldLabel(entry.field)} ${entry.value}`}
                onClick={() => { setError(""); setEditing({ field: entry.field, value: entry.value, replacing: entry.id }); }} data-component="PrivateMessengers">
                Edit
              </button>
              <button type="button" className="private-action" aria-label={`Remove ${fieldLabel(entry.field)} ${entry.value}`}
                disabled={busy} onClick={() => void remove(entry)} data-component="PrivateMessengers">
                Remove
              </button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="empty-note" data-component="PrivateMessengers">
          Nothing saved yet. Add {name}’s Signal, WhatsApp, Telegram, Instagram, phone, email or another link.
        </p>
      )}
      {editing ? (
        <form className="private-form" onSubmit={(event) => void submit(event)} data-component="PrivateMessengers">
          <label data-component="PrivateMessengers">
            <span>Type</span>
            <select value={editing.field} disabled={!!editing.replacing}
              onChange={(event) => { setError(""); setEditing({ ...editing, field: event.target.value as MessengerField }); }}>
              {MESSENGER_FIELDS.map(({ id, label }) => <option key={id} value={id}>{label}</option>)}
            </select>
          </label>
          <label data-component="PrivateMessengers">
            <span>{fieldLabel(editing.field)}</span>
            <input value={editing.value} autoFocus autoComplete="off" inputMode={editing.field === "phone" || editing.field === "whatsapp" ? "tel" : editing.field === "email" ? "email" : "text"}
              placeholder={MESSENGER_FIELDS.find(({ id }) => id === editing.field)!.placeholder}
              aria-invalid={!!error || undefined} aria-describedby={error ? "private-messenger-error" : undefined}
              onChange={(event) => { setError(""); setEditing({ ...editing, value: event.target.value }); }} />
          </label>
          {error ? <p id="private-messenger-error" role="alert" className="private-error" data-component="PrivateMessengers">{error}</p> : null}
          <div className="private-form-actions" data-component="PrivateMessengers">
            <button type="button" className="button" onClick={() => { setEditing(null); setError(""); }}>Cancel</button>
            <button type="submit" className="button primary" disabled={busy}>Save</button>
          </div>
        </form>
      ) : (
        <button type="button" className="button private-add" onClick={() => { setError(""); setEditing({ field: "signal", value: "" }); }} data-component="PrivateMessengers">
          Add a way to reach {name}
        </button>
      )}
    </section>
  );
}
