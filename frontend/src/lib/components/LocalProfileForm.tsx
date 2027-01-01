import { useState, type FormEvent, type ReactNode } from "react";
import { LegalDialog, legalHref, type LegalDoc } from "#lib/legal/LegalDocument";
import type { ProfileReason } from "#lib/local-profile";
import { PRIVATE_NAME_MAX, privateNameProblem } from "./PrivateNameField";
import { t, tRich, useLanguage, type MessageKey, type MessageParams } from "#lib/i18n";
import "./LocalProfileSheet.css";

/** A message key without placeholders. */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];
const why: Record<ProfileReason, PlainKey> = {
  profile: "profile.localReasonProfile",
  share: "profile.localReasonShare",
  connect: "profile.localReasonConnect",
  chat: "profile.localReasonChat",
  contact: "profile.localReasonContact",
  event: "profile.localReasonEvent",
};

/**
 * Compact guest sheet (owner, 30 Nov 2026): only the private name (how you introduce yourself)
 * and the required consent. Guests have no public username; it is chosen at signup. The device
 * identity is created only after "Continue" (the waiting `requireLocalProfile` promise resolves).
 */
export default function LocalProfileForm({ reason, renewal, initialName = "", onAccept, onCancel, onLogIn }: {
  reason: ProfileReason;
  renewal: boolean;
  initialName?: string;
  onAccept: (name: string) => void;
  onCancel: () => void;
  onLogIn?: () => void;
}) {
  useLanguage();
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
  const link = (target: LegalDoc, text: ReactNode) => (
    <a href={legalHref(target)} onClick={(event) => { event.preventDefault(); setDoc(target); }}>{text}</a>
  );
  return (
    <form className="local-profile-form" onSubmit={submit} aria-labelledby="local-profile-title" noValidate data-component="LocalProfileSheet">
      <h2 id="local-profile-title">{renewal ? t("profile.localTitleRenewal") : t("profile.localTitle")}</h2>
      <p className="local-profile-note">
        {renewal ? t("profile.localRenewalNote") : t(why[reason])}
        {reason !== "connect" && " " + t("profile.localStaysOnDevice")}
      </p>
      <label className="local-profile-field">
        <span>{t("profile.linkSheetName")}</span>
        <input
          name="name"
          autoComplete="given-name"
          autoCapitalize="words"
          maxLength={PRIVATE_NAME_MAX}
          placeholder={t("profile.localNamePlaceholder")}
          required
          value={name}
          aria-invalid={touched && !!problem}
          aria-describedby="local-profile-name-help"
          onChange={(event) => setName(event.currentTarget.value)}
        />
      </label>
      <p id="local-profile-name-help" className={touched && problem ? "local-profile-error" : "local-profile-help"} role={touched && problem ? "alert" : undefined}>
        {touched && problem ? problem : t("profile.localNameHelp")}
      </p>
      <label className="local-profile-consent">
        <input type="checkbox" required checked={agreed} aria-invalid={touched && !agreed} onChange={(event) => setAgreed(event.currentTarget.checked)} />
        <span>{tRich("profile.consentLabel", { terms: (text) => link("terms", text), privacy: (text) => link("privacy", text) })}</span>
      </label>
      {touched && !agreed ? <p className="local-profile-error" role="alert">{t("profile.localConsentError")}</p> : null}
      <p className="local-profile-help local-profile-more">{tRich("profile.localMoreLegal", { guidelines: (text) => link("guidelines", text), imprint: (text) => link("imprint", text) })}</p>
      <div className="local-profile-actions">
        <button type="button" className="button outline" onClick={onCancel}>{t("profile.notNow")}</button>
        <button type="submit" className="button primary" data-incomplete={!!problem || !agreed || undefined}>{t("common.continue")}</button>
      </div>
      {onLogIn ? <button type="button" className="button outline local-profile-login" onClick={onLogIn}>{t("onboarding.logIn")}</button> : null}
      {doc ? <LegalDialog doc={doc} onClose={() => setDoc(null)} /> : null}
    </form>
  );
}
