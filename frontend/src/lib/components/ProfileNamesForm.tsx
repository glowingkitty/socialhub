import { useState, type FormEvent } from "react";
import { normalizeUsername, usernameProblem } from "#lib/local-profile";
import PrivateNameField, { privateNameProblem } from "./PrivateNameField";
import "./LocalProfileSheet.css";

interface Props {
  username: string;
  /** Guests rename their local username here; an account username is shown, not changed. */
  usernameEditable: boolean;
  /** The saved private name (empty when none). */
  privateName: string;
  /** Save what changed; rejects with a message shown under the form. */
  onSave: (change: { username?: string; privateName?: string }) => Promise<void>;
  onCancel?: () => void;
}

/**
 * Edit profile: the public username next to the private name (how you introduce yourself,
 * end-to-end encrypted in the private profile). Only changed values are saved.
 */
export default function ProfileNamesForm({ username, usernameEditable, privateName, onSave, onCancel }: Props) {
  const [name, setName] = useState(username);
  const [personal, setPersonal] = useState(privateName);
  const [error, setError] = useState("");
  const [nameError, setNameError] = useState("");
  const [saving, setSaving] = useState(false);
  const [saved, setSaved] = useState(false);
  async function submit(event: FormEvent) {
    event.preventDefault();
    const usernameError = usernameEditable ? usernameProblem(name) : "";
    const personalError = privateNameProblem(personal, false);
    setError(usernameError);
    setNameError(personalError);
    if (usernameError || personalError) return;
    const change: { username?: string; privateName?: string } = {};
    if (usernameEditable && name !== username) change.username = name;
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
      <label className="local-profile-field">
        <span>Username</span>
        <input name="username" autoCapitalize="none" spellCheck={false} maxLength={40} value={name} readOnly={!usernameEditable}
          aria-describedby="profile-names-username-help" aria-invalid={!!error || undefined}
          onChange={(event) => { setName(normalizeUsername(event.currentTarget.value)); setError(""); setSaved(false); }} />
      </label>
      <p id="profile-names-username-help" className="local-profile-help">
        {usernameEditable ? "Public. Your connections receive a new username end-to-end encrypted." : "Public: everyone can find you by it."}
      </p>
      <PrivateNameField value={personal} error={nameError} disabled={saving}
        onChange={(value) => { setPersonal(value); setNameError(""); setSaved(false); }} />
      {error ? <p className="local-profile-error" role="alert">{error}</p> : null}
      {saved ? <p className="local-profile-help" role="status">Saved.</p> : null}
      <div className="local-profile-actions">
        {onCancel ? <button type="button" className="button outline" onClick={onCancel}>Cancel</button> : null}
        <button type="submit" className="button primary" disabled={saving}>{saving ? "Saving…" : "Save"}</button>
      </div>
    </form>
  );
}
