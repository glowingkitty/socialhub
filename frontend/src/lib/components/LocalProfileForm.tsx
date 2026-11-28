import { useState, type FormEvent } from "react";
import { LegalDialog, legalHref, type LegalDoc } from "#lib/legal/LegalDocument";
import {
  normalizeUsername,
  usernameProblem,
  type ProfileReason,
} from "#lib/local-profile";
import "./LocalProfileSheet.css";

const why: Record<ProfileReason, string> = {
  profile: "Create your profile on this device.",
  share: "Choose a username before you share your QR code.",
  connect: "Choose a username before you connect with someone.",
  chat: "Choose a username before you start chatting.",
  contact: "Choose a username before you save contacts.",
};

/**
 * Compact sheet: a username and the required consent. The device identity is created only
 * after "Continue" (the waiting `requireLocalProfile` promise resolves).
 */
export default function LocalProfileForm({ reason, renewal, initialName = "", onAccept, onCancel }: {
  reason: ProfileReason;
  renewal: boolean;
  initialName?: string;
  onAccept: (username: string) => void;
  onCancel: () => void;
}) {
  const [name, setName] = useState(initialName);
  const [agreed, setAgreed] = useState(false);
  const [touched, setTouched] = useState(false);
  const [doc, setDoc] = useState<LegalDoc | null>(null);
  const problem = usernameProblem(name);
  function submit(event: FormEvent) {
    event.preventDefault();
    setTouched(true);
    if (problem || !agreed) return;
    onAccept(name);
  }
  const link = (target: LegalDoc, text: string) => (
    <a href={legalHref(target)} onClick={(event) => { event.preventDefault(); setDoc(target); }}>{text}</a>
  );
  return (
    <form className="local-profile-form" onSubmit={submit} aria-labelledby="local-profile-title" noValidate data-component="LocalProfileSheet">
      <h2 id="local-profile-title">{renewal ? "Updated terms" : "Your profile"}</h2>
      <p className="local-profile-note">
        {renewal ? "Our Terms of Use or Privacy Policy changed. Please review and accept them to continue." : why[reason]}
        {" "}It stays on this device until you create an account.
      </p>
      <label className="local-profile-field">
        <span>Username</span>
        <input
          name="username"
          autoComplete="username"
          autoCapitalize="none"
          spellCheck={false}
          inputMode="text"
          maxLength={40}
          required
          value={name}
          aria-invalid={touched && !!problem}
          aria-describedby="local-profile-username-help"
          onChange={(event) => setName(normalizeUsername(event.currentTarget.value))}
        />
      </label>
      <p id="local-profile-username-help" className={touched && problem ? "local-profile-error" : "local-profile-help"} role={touched && problem ? "alert" : undefined}>
        {touched && problem ? problem : "Others see this name after you connect."}
      </p>
      <label className="local-profile-consent">
        <input type="checkbox" required checked={agreed} aria-invalid={touched && !agreed} onChange={(event) => setAgreed(event.currentTarget.checked)} />
        <span>I accept the {link("terms", "Terms of Use")} and the {link("privacy", "Privacy Policy")}</span>
      </label>
      {touched && !agreed ? <p className="local-profile-error" role="alert">Accept the Terms of Use and the Privacy Policy to continue.</p> : null}
      <p className="local-profile-help local-profile-more">See also the {link("guidelines", "Community Guidelines")} and the {link("imprint", "Imprint")}.</p>
      <div className="local-profile-actions">
        <button type="button" className="button outline" onClick={onCancel}>Not now</button>
        <button type="submit" className="button primary" data-incomplete={!!problem || !agreed || undefined}>Continue</button>
      </div>
      {doc ? <LegalDialog doc={doc} onClose={() => setDoc(null)} /> : null}
    </form>
  );
}
