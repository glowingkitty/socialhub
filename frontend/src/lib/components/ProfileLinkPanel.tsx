/**
 * Message someone through their profile link without an identity on this device
 * (docs/specs/profile-links.md): the same bottom sheet as group invites (GroupJoinPanel). It asks
 * for the name you introduce yourself with and acceptance of the Terms of Use and Privacy Policy;
 * then the device gets a guest identity and the end-to-end encrypted chat starts. No account.
 * Apple: `ProfileLinkSheet.swift`.
 */
import { useState, type FormEvent, type ReactNode } from "react";
import { LegalDialog, legalHref, type LegalDoc } from "#lib/legal/LegalDocument";
import { PRIVATE_NAME_MAX, privateNameProblem } from "./PrivateNameField";
import { t, tRich, useLanguage } from "#lib/i18n";
import "./LocalProfileSheet.css";
import "./GroupJoinSheet.css";

export type ProfileLinkStage = "ready" | "starting" | "error";

interface PanelProps {
  /** Their public name and picture. */
  name: string;
  avatar: string;
  stage: ProfileLinkStage;
  error: string;
  initialName?: string;
  onStart: (name: string) => void;
  onClose: () => void;
}

export default function ProfileLinkPanel({ name, avatar, stage, error, initialName = "", onStart, onClose }: PanelProps) {
  useLanguage();
  const [own, setOwn] = useState(initialName);
  const [agreed, setAgreed] = useState(false);
  const [touched, setTouched] = useState(false);
  const [doc, setDoc] = useState<LegalDoc | null>(null);
  const problem = privateNameProblem(own, true);
  const busy = stage === "starting";
  function submit(event: FormEvent) {
    event.preventDefault();
    setTouched(true);
    if (busy || problem || !agreed) return;
    onStart(own.trim());
  }
  const link = (target: LegalDoc, text: ReactNode) => (
    <a href={legalHref(target)} onClick={(event) => { event.preventDefault(); setDoc(target); }}>{text}</a>
  );
  if (stage === "error") {
    return (
      <div className="local-profile-form gj" data-component="ProfileLinkPanel">
        <h2 id="profile-link-title">{t("profile.linkSheetTitle", { name })}</h2>
        <p role="alert" className="gj-problem">{error}</p>
        <div className="local-profile-actions">
          <button type="button" className="button primary" onClick={onClose}>{t("common.close")}</button>
        </div>
      </div>
    );
  }
  return (
    <form className="local-profile-form gj" onSubmit={submit} aria-labelledby="profile-link-title" noValidate data-component="ProfileLinkPanel">
      <div className="gj-head">
        {avatar ? <img className="gj-photo" src={avatar} alt="" /> : null}
        <h2 id="profile-link-title">{t("profile.linkSheetTitle", { name })}</h2>
        <p className="local-profile-note">{t("profile.linkSheetNote")}</p>
      </div>
      <label className="local-profile-field">
        <span>{t("profile.linkSheetName")}</span>
        <input name="name" autoComplete="given-name" autoCapitalize="words" maxLength={PRIVATE_NAME_MAX} placeholder={t("profile.linkSheetNamePlaceholder")}
          required value={own} disabled={busy} aria-invalid={touched && !!problem} aria-describedby="profile-link-name-help"
          onChange={(event) => setOwn(event.currentTarget.value)} />
      </label>
      <p id="profile-link-name-help" className={touched && problem ? "local-profile-error" : "local-profile-help"} role={touched && problem ? "alert" : undefined}>
        {touched && problem ? problem : t("profile.linkSheetHelp", { name })}
      </p>
      <label className="local-profile-consent">
        <input type="checkbox" required checked={agreed} disabled={busy} aria-invalid={touched && !agreed} onChange={(event) => setAgreed(event.currentTarget.checked)} />
        <span>{tRich("profile.consentLabel", { terms: (text) => link("terms", text), privacy: (text) => link("privacy", text) })}</span>
      </label>
      {touched && !agreed ? <p className="local-profile-error" role="alert">{t("profile.linkSheetConsentError")}</p> : null}
      {error ? <p className="local-profile-error" role="alert">{error}</p> : null}
      <div className="local-profile-actions">
        <button type="button" className="button outline" onClick={onClose}>{busy ? t("common.cancel") : t("profile.notNow")}</button>
        <button type="submit" className="button primary" disabled={busy} data-incomplete={!!problem || !agreed || undefined}>
          {busy ? t("profile.linkSheetStarting") : t("profile.linkSheetStart")}
        </button>
      </div>
      {doc ? <LegalDialog doc={doc} onClose={() => setDoc(null)} /> : null}
    </form>
  );
}
