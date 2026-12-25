/**
 * Removal request form (DSA Art. 16 notice and action; owner decision 6 Dec 2026, fix 7;
 * docs/specs/removal-requests.md). Anyone can use it, with or without an account: at the public
 * address /removal-request and in Settings → Request removal. It asks what the request is about
 * (a link or where it is), the reason, an explanation, a contact email (used only to answer) and
 * a statement of good faith, then shows the confirmation of receipt with its reference.
 * Native: RemovalRequestForm.swift.
 */
import { useId, useState } from "react";
import type { CatalogRemovalReason, RemovalReason, RemovalReceipt, RemovalRequest, RemovalTarget } from "#lib/backend/types";
import { REMOVAL_REASONS } from "#lib/report-reasons";
import "../RemovalRequestForm.css";
import SettingsGlyph, { type SettingsGlyphName } from "../SettingsGlyph";
import { SettingsChoiceRows, SettingsSwitchRow } from "../SettingsRow";
import { t, type PlainMessageKey } from "#lib/i18n";

/** Shown labels of `REMOVAL_REASONS` (report-reasons.ts keeps canonical English). */
const REASON_TEXT: Record<RemovalRequest["reason"], PlainMessageKey> = {
  intimate_image: "requests.removalReasonIntimate",
  sextortion: "requests.removalReasonSextortion",
  fake_image: "requests.removalReasonFake",
  impersonation: "requests.removalReasonImpersonation",
  child_safety: "requests.removalReasonChild",
  illegal_content: "requests.removalReasonOther",
  place_owner: "requests.removalReasonOwner",
  wrong_information: "requests.removalReasonWrong",
  privacy: "requests.removalReasonPrivacy",
  image_copyright: "requests.removalReasonCopyright",
  other: "requests.removalReasonOtherCatalog",
};

/** Short labels for the long reasons: [label, line under it]; the full text stays the spoken name. */
const SHORT_REASON: Partial<Record<RemovalRequest["reason"], [PlainMessageKey, PlainMessageKey]>> = {
  intimate_image: ["requests.psReasonIntimate", "requests.psReasonIntimateDetail"],
  sextortion: ["requests.psReasonSextortion", "requests.psReasonSextortionDetail"],
};
const REASON_GLYPH: Partial<Record<RemovalRequest["reason"], SettingsGlyphName>> = {
  intimate_image: "eyeOff", sextortion: "shield", fake_image: "photo", impersonation: "person", child_safety: "heart",
  illegal_content: "flag", place_owner: "key", wrong_information: "edit", privacy: "lock", image_copyright: "photo", other: "info",
};

const CATALOG_REASONS: CatalogRemovalReason[] = ["place_owner", "wrong_information", "privacy", "image_copyright", "other"];

interface Props {
  target?: RemovalTarget;
  submit: (request: RemovalRequest) => Promise<RemovalReceipt>;
  /** Previews: start with this confirmation. */
  receipt?: RemovalReceipt;
}

/** The statement of good faith (read when shown, in the UI language). */
export const goodFaithText = () => t("requests.removalGoodFaith");

function failure(error: unknown) {
  const message = String((error as Error)?.message ?? error);
  if (/429|rate/.test(message)) return t("requests.removalRateLimited");
  if (/invalid_email/.test(message)) return t("requests.removalInvalidEmail");
  return t("requests.removalFailed");
}

/** The public page at /removal-request: no account, no sign-in, nothing else of the app. */
export function RemovalRequestPage({ submit }: Pick<Props, "submit">) {
  return (
    <main className="removal-page" data-page="removal-request">
      <nav className="legal-nav" aria-label="SocialHub" /* i18n-ignore: brand */>
        <a href="/#people" className="legal-back">{t("requests.removalBackToApp")}</a>
        <a href="/legal/guidelines">{t("requests.communityGuidelines")}</a>
      </nav>
      <h1>{t("requests.removalSettingsLabel")}</h1>
      <RemovalRequestForm submit={submit} />
    </main>
  );
}

export default function RemovalRequestForm({ submit, target, receipt: initial }: Props) {
  const [about, setAbout] = useState("");
  const onlyPhoto = target?.kind === "space_photo";
  const reasons = target ? onlyPhoto ? ["image_copyright"] as const : CATALOG_REASONS : REMOVAL_REASONS.map(([value]) => value as RemovalReason);
  const [reason, setReason] = useState<RemovalRequest["reason"] | null>(onlyPhoto ? "image_copyright" : null);
  const [explanation, setExplanation] = useState("");
  const [email, setEmail] = useState("");
  const [goodFaith, setGoodFaith] = useState(false);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState("");
  const [receipt, setReceipt] = useState<RemovalReceipt | null>(initial ?? null);
  const ids = useId();
  const ready = (!!target || !!about.trim()) && !!reason && !!explanation.trim()
    && ((!!target && !email.trim()) || /\S+@\S+\.\S+/.test(email.trim())) && goodFaith;

  if (receipt) {
    return (
      <section className="removal-request" data-component="RemovalRequestForm" data-step="received">
        <div className="removal-receipt" role="status">
          <h2>{t("requests.removalReceivedTitle")}</h2>
          <p>{t(target && !email.trim() ? "requests.catalogRemovalReceived" : "requests.removalReceivedBody")}</p>
          <p className="removal-reference">{t("requests.removalReferenceLabel")} <span data-reference>{receipt.id}</span></p>
          {(!target || email.trim()) && <p className="removal-hint">{t("requests.removalEmailed")}</p>}
        </div>
        {!target && <button type="button" className="button" onClick={() => {
          setReceipt(null);
          setAbout("");
          setReason(null);
          setExplanation("");
          setGoodFaith(false);
          setError("");
        }}>{t("requests.removalAnother")}</button>}
      </section>
    );
  }

  return (
    <form className="removal-request" data-component="RemovalRequestForm" data-step="form" noValidate onSubmit={async (event) => {
      event.preventDefault();
      if (!ready || !reason || sending) return;
      setSending(true);
      setError("");
      try {
        setReceipt(await submit({ about: about.trim(), target, reason, explanation: explanation.trim(), email: email.trim(), goodFaith }));
      } catch (problem) {
        setError(failure(problem));
      } finally {
        setSending(false);
      }
    }}>
      <p className="removal-intro">{t(target ? "requests.catalogRemovalIntro" : "requests.psRemovalIntro")}</p>
      {!target && <><p className="removal-hint">{t("requests.removalDanger")}</p>
      <label className="removal-field">
        {t("requests.removalAbout")}
        <span className="removal-hint" id={`${ids}-about`}>{t("requests.removalAboutHint")}</span>
        <textarea rows={2} maxLength={2000} value={about} aria-describedby={`${ids}-about`} onChange={(event) => setAbout(event.currentTarget.value)} />
      </label></>}
      <fieldset className="removal-reasons">
        <legend>{t("requests.removalReasonLegend")}</legend>
        {/* Full-width choice rows; a long reason shows a short label and keeps its full name for screen readers. */}
        <div className="settings-rows" data-grouped>
          <SettingsChoiceRows label={t("requests.removalReasonLegend")} value={(reason ?? "") as string} onChange={(value) => setReason(value as RemovalRequest["reason"])}
            options={reasons.map((value) => {
              const short = SHORT_REASON[value];
              return { value, icon: <SettingsGlyph name={REASON_GLYPH[value] ?? "flag"} />, label: short ? t(short[0]) : t(REASON_TEXT[value]),
                detail: short ? t(short[1]) : undefined, name: short ? t(REASON_TEXT[value]) : undefined };
            })} />
        </div>
      </fieldset>
      <label className="removal-field">
        {t("requests.removalWhy")}
        <span className="removal-hint" id={`${ids}-why`}>{t("requests.removalWhyHint")}</span>
        <textarea rows={4} maxLength={4000} value={explanation} aria-describedby={`${ids}-why`} onChange={(event) => setExplanation(event.currentTarget.value)} />
      </label>
      <label className="removal-field">
        {t(target ? "requests.removalEmailOptional" : "requests.removalEmail")}
        <span className="removal-hint" id={`${ids}-email`}>{t("requests.removalEmailHint")}</span>
        <input type="email" autoComplete="email" maxLength={254} value={email} aria-describedby={`${ids}-email`} onChange={(event) => setEmail(event.currentTarget.value)} />
      </label>
      {/* The declaration stays readable in full; the switch confirms it. */}
      <p className="removal-hint" data-good-faith>{goodFaithText()}</p>
      <div className="settings-rows" data-grouped>
        <SettingsSwitchRow icon={<SettingsGlyph name="shield" />} label={t("requests.psGoodFaithConfirm")} name={goodFaithText()}
          checked={goodFaith} testId="removal-good-faith" onChange={setGoodFaith} />
      </div>
      <p className="removal-hint">
        {t("requests.removalRetention")}{" "}
        <a href="/legal/privacy">{t("requests.privacyPolicy")}</a>
      </p>
      {error ? <p className="removal-error" role="alert">{error}</p> : null}
      <div className="removal-actions">
        <button type="submit" className="button primary" disabled={!ready || sending}>{sending ? t("requests.removalSending") : t("requests.removalSend")}</button>
      </div>
    </form>
  );
}
