import { useState, type FormEvent } from "react";
import { LegalDialog, legalHref, type LegalDoc } from "#lib/legal/LegalDocument";
import type { ProfileReason } from "#lib/local-profile";
import { PRIVATE_NAME_MAX, privateNameProblem } from "./PrivateNameField";
import "./LocalProfileSheet.css";

const why: Record<ProfileReason, string> = {
  profile: "Tell people you meet who you are.",
  share: "Add your name before you share your QR code.",
  connect: "Add your name before you connect with someone.",
  chat: "Add your name before you start chatting.",
  contact: "Add your name before you save contacts.",
};

/**
 * Compact guest sheet (owner, 30 Nov 2026): only the private name (how you introduce yourself)
 * and the required consent. Guests have no public username; it is chosen at signup. The device
 * identity is created only after "Continue" (the waiting `requireLocalProfile` promise resolves).
 */
export default function LocalProfileForm({ reason, renewal, initialName = "", onAccept, onCancel }: {
  reason: ProfileReason;
  renewal: boolean;
  initialName?: string;
  onAccept: (name: string) => void;
  onCancel: () => void;
}) {
  const [name, setName] = useState(initialName);
  const [agreed, setAgreed] = useState(false);
  const [touched, setTouched] = useState(false);
  const [doc, setDoc] = useState<LegalDoc | null>(null);
  const problem = privateNameProblem(name, true);
  function submit(event: FormEvent) {
    event.preventDefault();
    setTouched(true);
    if (problem || !agreed) return;
    onAccept(name.trim());
  }
  const link = (target: LegalDoc, text: string) => (
    <a href={legalHref(target)} onClick={(event) => { event.preventDefault(); setDoc(target); }}>{text}</a>
  );
  return (
    <form className="local-profile-form" onSubmit={submit} aria-labelledby="local-profile-title" noValidate data-component="LocalProfileSheet">
      <h2 id="local-profile-title">{renewal ? "Updated terms" : "Your profile"}</h2>
      <p className="local-profile-note">
        {renewal ? "Our Terms of Use or Privacy Policy changed. Please review and accept them to continue." : why[reason]}
        {reason !== "connect" && " It stays on this device until you create an account."}
      </p>
      <label className="local-profile-field">
        <span>Your name</span>
        <input
          name="name"
          autoComplete="given-name"
          autoCapitalize="words"
          maxLength={PRIVATE_NAME_MAX}
          placeholder="e.g. Marco"
          required
          value={name}
          aria-invalid={touched && !!problem}
          aria-describedby="local-profile-name-help"
          onChange={(event) => setName(event.currentTarget.value)}
        />
      </label>
      <p id="local-profile-name-help" className={touched && problem ? "local-profile-error" : "local-profile-help"} role={touched && problem ? "alert" : undefined}>
        {touched && problem ? problem : "How you introduce yourself. People you connect with see it, end-to-end encrypted."}
      </p>
      <label className="local-profile-consent">
        <input type="checkbox" required checked={agreed} aria-invalid={touched && !agreed} onChange={(event) => setAgreed(event.currentTarget.checked)} />
        <span>I’m 16 or older and accept the {link("terms", "Terms of Use")} and the {link("privacy", "Privacy Policy")}</span>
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
