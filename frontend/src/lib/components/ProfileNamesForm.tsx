import { useState, type FormEvent } from "react";
import PrivateNameField, { privateNameProblem } from "./PrivateNameField";
import "./LocalProfileSheet.css";

interface Props {
  /** The account's public username (shown, not changed); empty for a guest, who has none. */
  username: string;
  /** The saved private name (empty when none). */
  privateName: string;
  /** A guest's private name is their only name, so it cannot be cleared. */
  nameRequired?: boolean;
  /** Save what changed; rejects with a message shown under the form. */
  onSave: (change: { privateName?: string }) => Promise<void>;
  onCancel?: () => void;
}

/**
 * Edit profile: the public username next to the private name (how you introduce yourself,
 * end-to-end encrypted in the private profile). Guests have no username (owner, 30 Nov 2026):
 * they choose one when they create an account.
 */
export default function ProfileNamesForm({ username, privateName, nameRequired = false, onSave, onCancel }: Props) {
  const [personal, setPersonal] = useState(privateName);
  const [error, setError] = useState("");
  const [nameError, setNameError] = useState("");
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  async function submit(event: FormEvent) {
    event.preventDefault();
    const personalError = privateNameProblem(personal, nameRequired);
    setError("");
    setNameError(personalError);
    if (personalError) return;
    const change: { privateName?: string } = {};
    if (personal.trim() !== privateName.trim()) change.privateName = personal.trim();
    setSaving(true);
    try {
      await onSave(change);
      setSaved(true);
    } catch (failure) {
      setError(failure instanceof Error ? failure.message : String(failure));
    } finally {
      setSaving(false);
    }
  }
  return (
    <form className="local-profile-form profile-names-form" onSubmit={(event) => void submit(event)} noValidate aria-label="Your names" data-component="ProfileNamesForm">
      {username ? (
        <>
          <label className="local-profile-field">
            <span>Username</span>
            <input name="username" autoCapitalize="none" spellCheck={false} maxLength={40} value={username} readOnly
              aria-describedby="profile-names-username-help" />
          </label>
          <p id="profile-names-username-help" className="local-profile-help">Public: everyone can find you by it.</p>
        </>
      ) : null}
      <PrivateNameField value={personal} error={nameError} disabled={saving}
        onChange={(value) => { setPersonal(value); setNameError(""); setSaved(false); }} />
      {username ? null : <p className="local-profile-help">You choose a public username when you create an account.</p>}
      {error ? <p className="local-profile-error" role="alert">{error}</p> : null}
      {saved ? <p className="local-profile-help" role="status">Saved.</p> : null}
      <div className="local-profile-actions">
        {onCancel ? <button type="button" className="button outline" onClick={onCancel}>Cancel</button> : null}
        <button type="submit" className="button primary" disabled={saving}>{saving ? "Saving…" : "Save"}</button>
      </div>
    </form>
  );
}
