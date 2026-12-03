import { useEffect, useState, type FormEvent } from "react";
import { backend } from "#lib/backend";
import { notify, type ContactDraft } from "#lib/demo";
import { MESSENGER_FIELDS, messengerCaption, messengerEntries, withMessenger, withoutMessenger, type MessengerEntry, type MessengerField } from "#lib/private-messengers";
import type { CoreAccount, SharedProfile } from "#lib/backend/types";
import type { LinkedAccount } from "#lib/types";
import PlatformIcon, { type IconPlatform } from "./PlatformIcon";
import "./PrivateMessengers.css";

const icon = (field: MessengerField): IconPlatform =>
  field === "phone" ? "phone" : field === "email" || field === "other" ? "link" : field;
const fieldLabel = (field: MessengerField) => MESSENGER_FIELDS.find(({ id }) => id === field)!.label;

const toLinked = (accounts: CoreAccount[] = []): LinkedAccount[] => accounts.map((account, index) => ({
  id: account.id ?? `own-${index}`, platform: account.platform as LinkedAccount["platform"], kind: account.kind ?? "", raw: account.raw,
  href: account.href ?? null, label: account.label ?? account.raw, addedAt: "", via: "typed",
  ...(account.handle ? { handle: account.handle } : {}), ...(account.phone ? { phone: account.phone } : {}),
}));
// The private profile's account shape has no ids (the core refuses unknown keys).
const toCore = (accounts: LinkedAccount[]): CoreAccount[] => accounts.map(({ platform, kind, raw, href, label, handle, phone }) =>
  Object.fromEntries(Object.entries({ platform, kind, raw, href: href ?? undefined, label, handle, phone }).filter(([, value]) => value !== undefined)) as unknown as CoreAccount);

/**
 * Your own About me (real build): the messengers people see after scanning your QR. They are
 * end-to-end encrypted in your private profile; the key is in your QR (docs/specs/private-profile.md).
 */
export default function OwnSharedProfile() {
  const api = backend().sharedProfile;
  const [shared, setShared] = useState<SharedProfile | null>(null);
  const [form, setForm] = useState<{ field: MessengerField; value: string; replacing?: string } | null>(null);
  const [editing, setEditing] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    void api?.get().then(setShared, () => setShared({}));
  }, [api]);
  if (!api || !shared) return null;

  const draft = (): ContactDraft => ({ name: "", phone: shared.phone ?? "", email: shared.email ?? "", homeCities: [], meetingPlace: null, homeAddress: null, homeCityPoints: {}, accounts: toLinked(shared.accounts) });
  const entries: MessengerEntry[] = messengerEntries({ accounts: toLinked(shared.accounts), phone: shared.phone ?? "", email: shared.email ?? "" });
  async function store(next: ContactDraft) {
    try {
      setShared(await api!.set({ ...shared, accounts: toCore(next.accounts), phone: next.phone || null, email: next.email || null }));
      return true;
    } catch (failure) {
      notify((failure as Error).message);
      return false;
    }
  }
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!form) return;
    const next = withMessenger(draft(), form.field, form.value, form.replacing);
    if ("error" in next) return setError(next.error);
    if (await store(next)) {
      setForm(null);
      setError("");
      notify("Saved. People who scan your QR will see it.");
    }
  }

  return (
    <section className="about-messengers" aria-label="Shared with people who scan your QR" data-component="PrivateMessengers">
      <h2 className="messenger-heading" data-component="PrivateMessengers">Ways to reach me</h2>
      <p className="row-hint" data-component="PrivateMessengers">People who scan your QR see these</p>
      <ul className="messenger-circles" data-component="PrivateMessengers">
        {entries.map((entry) => (
          <li key={entry.id} data-field={entry.field} data-component="PrivateMessengers">
            {editing ? (
              <>
                <button type="button" className="messenger-circle" aria-label={`Edit ${fieldLabel(entry.field)} ${entry.value}`}
                  onClick={() => { setError(""); setForm({ field: entry.field, value: entry.profilePlatform || entry.field === "signal" ? entry.href ?? entry.value : entry.value, replacing: entry.id }); }} data-component="PrivateMessengers">
                  <PlatformIcon platform={icon(entry.field)} />
                </button>
                <button type="button" className="remove-badge" aria-label={`Remove ${fieldLabel(entry.field)} ${entry.value}`}
                  onClick={() => void store(withoutMessenger(draft(), entry.id))} data-component="PrivateMessengers">×</button>
              </>
            ) : (
              <span className="messenger-circle" role="img" aria-label={`${fieldLabel(entry.field)} ${entry.value}`} data-component="PrivateMessengers">
                <PlatformIcon platform={icon(entry.field)} />
              </span>
            )}
            <small data-component="PrivateMessengers">{messengerCaption(entry)}</small>
            {entry.field === "signal" && !entry.href &&
              <small className="messenger-username" data-component="PrivateMessengers">{entry.value}</small>}
          </li>
        ))}
        <li data-component="PrivateMessengers">
          <button type="button" className="messenger-circle add-circle" aria-label="Add a way to reach you" aria-expanded={!!form && !form.replacing}
            onClick={() => { setError(""); setEditing(false); setForm(form && !form.replacing ? null : { field: "signal", value: "" }); }} data-component="PrivateMessengers">
            <span aria-hidden="true">+</span>
          </button>
          <small data-component="PrivateMessengers">Add</small>
        </li>
      </ul>
      {entries.length ? (
        <button type="button" className="edit-toggle" aria-pressed={editing} onClick={() => { setEditing(!editing); setForm(null); }} data-component="PrivateMessengers">
          {editing ? "Done" : "Edit"}
        </button>
      ) : null}
      {form ? (
        <form className="private-form" onSubmit={(event) => void submit(event)} data-component="PrivateMessengers">
          <label data-component="PrivateMessengers">
            <span>Type</span>
            <select value={form.field} disabled={!!form.replacing} onChange={(event) => { setError(""); setForm({ ...form, field: event.target.value as MessengerField }); }}>
              {MESSENGER_FIELDS.map(({ id, label }) => <option key={id} value={id}>{label}</option>)}
            </select>
          </label>
          <label data-component="PrivateMessengers">
            <span>{fieldLabel(form.field)}</span>
            <input value={form.value} autoFocus autoComplete="off" placeholder={MESSENGER_FIELDS.find(({ id }) => id === form.field)!.placeholder}
              aria-invalid={!!error || undefined} onChange={(event) => { setError(""); setForm({ ...form, value: event.target.value }); }} />
          </label>
          {error ? <p role="alert" className="private-error" data-component="PrivateMessengers">{error}</p> : null}
          <div className="private-form-actions" data-component="PrivateMessengers">
            <button type="button" className="button" onClick={() => { setForm(null); setError(""); }}>Cancel</button>
            <button type="submit" className="button primary">Save</button>
          </div>
        </form>
      ) : null}
    </section>
  );
}
