/**
 * Account protection (docs/specs/login.md): the status and the second-step choice in
 * Settings → Security, the authenticator setup, the "turn off" warning, saving a recovery key
 * (password manager, PDF, copy, then "type the last 4 characters"), and the one friendly
 * "Protect your account" card. Apple: apple/SocialHub/Sources/Features/Security/AccountProtectionViews.swift
 * (same copy in `ProtectionCopy`).
 */
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import QRCode from "qrcode";
import Modal from "#lib/Modal";
import { notify } from "#lib/demo";
import type { AccountProtection as Protection, SecondFactor, SecurityBackend } from "#lib/backend/types";
import { lastFour, recoveryKeyPdf } from "#lib/recovery-key-pdf";
import { PROTECT_COPY, recoveryPromptDeferred } from "#lib/protect-account";
import { backend } from "#lib/backend";
import { core } from "#lib/backend/real";
import { latestNotificationPrompt, notificationAsk } from "#lib/notification-ask-flow";
import { ReauthDialog as ReauthLazy } from "./SecuritySettings";
import { t } from "#lib/i18n";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsValueRow } from "../SettingsRow";
import "../NotificationAskCard.css";
import "../AccountProtection.css";

/** The wording (getters: translated when read; Apple `ProtectionCopy`, same `privacy.protection*` keys). */
export const PROTECTION_COPY = {
  get title() { return t("privacy.protectionTitle"); },
  get protected() { return t("privacy.protectionProtected"); },
  get partly() { return t("privacy.protectionPartly"); },
  get atRisk() { return t("privacy.protectionAtRisk"); },
  passkeys: (n: number) => t("privacy.protectionPasskeys", { count: n }),
  get recoveryOn() { return t("privacy.protectionRecoveryOn"); },
  get recoveryOff() { return t("privacy.protectionRecoveryOff"); },
  get factorLine(): Record<SecondFactor, string> {
    return { email: t("privacy.protectionFactorLineEmail"), authenticator: t("privacy.protectionFactorLineAuthenticator"), off: t("privacy.protectionFactorLineOff") };
  },
  get factorTitle() { return t("privacy.protectionFactorTitle"); },
  get factorNote() { return t("privacy.protectionFactorNote"); },
  get factorEmail() { return t("privacy.protectionFactorEmail"); },
  get factorEmailNote() { return t("privacy.protectionFactorEmailNote"); },
  get factorAuthenticator() { return t("privacy.protectionFactorAuthenticator"); },
  get factorAuthenticatorNote() { return t("privacy.protectionFactorAuthenticatorNote"); },
  get factorOff() { return t("privacy.protectionFactorOff"); },
  get factorOffNote() { return t("privacy.protectionFactorOffNote"); },
  get offTitle() { return t("privacy.protectionOffTitle"); },
  get offWarning() { return t("privacy.protectionOffWarning"); },
  get offPassword() { return t("privacy.protectionOffPassword"); },
  get offConfirm() { return t("privacy.protectionOffConfirm"); },
  get offDone() { return t("privacy.protectionOffDone"); },
  get onDone() { return t("privacy.protectionOnDone"); },
  get wrongPassword() { return t("privacy.protectionWrongPassword"); },
  get authTitle() { return t("privacy.protectionAuthTitle"); },
  get authNote() { return t("privacy.protectionAuthNote"); },
  get authKey() { return t("privacy.protectionAuthKey"); },
  get authCode() { return t("privacy.protectionAuthCode"); },
  get authConfirm() { return t("privacy.protectionAuthConfirm"); },
  get savedTitle() { return t("privacy.protectionSavedTitle"); },
  get savedNote() { return t("privacy.protectionSavedNote"); },
  get saveToPasswords() { return t("privacy.protectionSaveToPasswords"); },
  get downloadPdf() { return t("privacy.protectionDownloadPdf"); },
  get copy() { return t("common.copy"); },
  get confirmLabel() { return t("privacy.protectionConfirmLabel"); },
  get confirmNote() { return t("privacy.protectionConfirmNote"); },
  get confirmDone() { return t("common.done"); },
};

export const errorText = (error: unknown) => {
  const text = String((error as Error)?.message ?? error);
  if (text.includes("wrong_password")) return PROTECTION_COPY.wrongPassword;
  if (text.includes("invalid_authenticator_code")) return t("privacy.protectionErrorCodeWrong");
  if (text.includes("passkey_cancelled")) return t("privacy.errorPasskeyCancelled");
  if (text.includes("too_many_attempts")) return t("privacy.errorTooManyAttempts");
  return t("common.errorGeneric");
};

/** The status at the top of Settings → Security. */
/** The one-line protection state for Settings → Security (a notice; a warning when at risk). */
export function protectionHeadline(protection: Protection) {
  const off = protection.secondFactor === "off";
  const safe = protection.recoveryKey || protection.passkeys > 0;
  return { text: !off && safe ? PROTECTION_COPY.protected : off ? PROTECTION_COPY.atRisk : PROTECTION_COPY.partly, risk: off };
}

export function ProtectionSummary({ protection }: { protection: Protection | null }) {
  if (!protection) return null;
  const off = protection.secondFactor === "off";
  const safe = protection.recoveryKey || protection.passkeys > 0;
  const level = off ? "risk" : safe ? "good" : "partly";
  return (
    <div className="protection-summary" data-protection={level}>
      <span className="protection-shield" aria-hidden="true">
        <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
          <path d="M12 3 5 6v5c0 4.5 3 8.3 7 10 4-1.7 7-5.5 7-10V6z" />{level === "good" ? <path d="m9 12 2 2 4-4" /> : <path d="M12 8v5M12 16.5v.01" />}
        </svg>
      </span>
      <div>
        <p className="protection-headline">{level === "good" ? PROTECTION_COPY.protected : off ? PROTECTION_COPY.atRisk : PROTECTION_COPY.partly}</p>
        <ul className="protection-facts">
          <li>{PROTECTION_COPY.passkeys(protection.passkeys)}</li>
          <li>{protection.recoveryKey ? PROTECTION_COPY.recoveryOn : PROTECTION_COPY.recoveryOff}</li>
          <li>{PROTECTION_COPY.factorLine[protection.secondFactor]}</li>
        </ul>
      </div>
    </div>
  );
}

/**
 * The second-step choice. `run` wraps changes that may need "Confirm it’s you" (it retries
 * after the re-authentication); `onChanged` reloads the status.
 */
export function SecondFactorChoice({ security, protection, run, onChanged }: {
  security: SecurityBackend;
  protection: Protection | null;
  run: (change: () => Promise<void>) => Promise<void>;
  onChanged: () => Promise<void> | void;
}) {
  const [setup, setSetup] = useState(false);
  const [turningOff, setTurningOff] = useState(false);
  const current = protection?.secondFactor;
  const options: [SecondFactor, string, string][] = [
    ["email", PROTECTION_COPY.factorEmail, PROTECTION_COPY.factorEmailNote],
    ["authenticator", PROTECTION_COPY.factorAuthenticator, PROTECTION_COPY.factorAuthenticatorNote],
    ["off", PROTECTION_COPY.factorOff, PROTECTION_COPY.factorOffNote],
  ];
  function choose(method: SecondFactor) {
    if (!protection || method === current) return;
    if (method === "off") return setTurningOff(true);
    if (method === "authenticator" && !protection.authenticatorEnrolled) return setSetup(true);
    void run(async () => {
      await security.setSecondFactor(method);
      notify(PROTECTION_COPY.onDone);
      await onChanged();
    });
  }
  const icons: Record<SecondFactor, "mail" | "device" | "block"> = { email: "mail", authenticator: "device", off: "block" };
  // A row with the current step that opens the three choices (owner, 23 Dec 2026); the
  // authenticator setup and the "turn off" warning keep their own confirmation.
  return (
    <>
      <SettingsValueRow icon={<SettingsGlyph name="device" />} label={PROTECTION_COPY.factorTitle} testId="second-factor"
        value={current ?? "email"} disabled={!protection} display={protection ? undefined : "…"} onChange={choose}
        options={options.map(([method, label, note]) => ({ value: method, label, detail: note, icon: <SettingsGlyph name={icons[method]} /> }))} />
      {setup ? <AuthenticatorSetupDialog security={security} onClose={() => setSetup(false)} onDone={async () => {
        setSetup(false);
        await run(async () => {
          await security.setSecondFactor("authenticator");
          notify(PROTECTION_COPY.onDone);
          await onChanged();
        });
      }} /> : null}
      {turningOff ? <TurnOffDialog onClose={() => setTurningOff(false)} onConfirm={(password) => {
        setTurningOff(false);
        void run(async () => {
          await security.setSecondFactor("off", password);
          notify(PROTECTION_COPY.offDone);
          await onChanged();
        });
      }} /> : null}
    </>
  );
}

function TurnOffDialog({ onConfirm, onClose }: { onConfirm: (password: string) => void; onClose: () => void }) {
  const [password, setPassword] = useState("");
  return (
    <Modal className="privacy-dialog" aria-label={PROTECTION_COPY.offTitle} onClose={onClose} data-component="SecondFactorOffDialog">
      <h2>{PROTECTION_COPY.offTitle}</h2>
      <form noValidate onSubmit={(event) => { event.preventDefault(); if (password) onConfirm(password); }}>
        <p className="protection-warning" role="alert">{PROTECTION_COPY.offWarning}</p>
        <label className="privacy-field"><span>{PROTECTION_COPY.offPassword}</span>
          <input type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.currentTarget.value)} /></label>
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
          <button type="submit" className="button danger" disabled={!password}>{PROTECTION_COPY.offConfirm}</button>
        </div>
      </form>
    </Modal>
  );
}

export function AuthenticatorSetupDialog({ security, onDone, onClose }: { security: SecurityBackend; onDone: () => void; onClose: () => void }) {
  const [setup, setSetup] = useState<{ secret: string; image: string } | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    let live = true;
    security.startAuthenticator().then(async ({ secret, uri }) => {
      const image = await QRCode.toDataURL(uri, { margin: 1, width: 192 });
      if (live) setSetup({ secret, image });
    }, (failure) => setError(errorText(failure)));
    return () => { live = false; };
  }, [security]);
  async function confirm(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError("");
    try {
      await security.confirmAuthenticator(code);
      onDone();
    } catch (failure) {
      setError(errorText(failure));
      setBusy(false);
    }
  }
  return (
    <Modal className="privacy-dialog" aria-label={PROTECTION_COPY.authTitle} onClose={busy ? undefined : onClose} data-component="AuthenticatorSetupDialog">
      <h2>{PROTECTION_COPY.authTitle}</h2>
      <form noValidate onSubmit={(e) => void confirm(e)} aria-busy={busy}>
        <p>{PROTECTION_COPY.authNote}</p>
        {setup ? <>
          <img className="authenticator-qr" alt={t("privacy.protectionAuthQrLabel")} src={setup.image} width="192" height="192" />
          <p className="authenticator-key"><span>{PROTECTION_COPY.authKey}</span><code aria-label={PROTECTION_COPY.authKey}>{setup.secret.match(/.{1,4}/g)?.join(" ")}</code></p>
        </> : <p role="status">{t("privacy.protectionPreparing")}</p>}
        <label className="privacy-field"><span>{PROTECTION_COPY.authCode}</span>
          <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.currentTarget.value.replace(/\D/g, ""))} /></label>
        {error ? <p className="privacy-error" role="alert">{error}</p> : null}
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose} disabled={busy}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={busy || !setup || code.length !== 6}>{PROTECTION_COPY.authConfirm}</button>
        </div>
      </form>
    </Modal>
  );
}

/** Whether this browser can save to its password manager (Chromium's Credential Management). */
const canSaveToPasswords = () => typeof window !== "undefined" && "PasswordCredential" in window;

/** A new recovery key: save it, then type its last 4 characters to finish. */
export function RecoveryKeySave({ keyText, email, onDone }: { keyText: string; email: string; onDone: () => void }) {
  const [typed, setTyped] = useState("");
  const id = useId();
  const ok = typed.trim().toUpperCase() === lastFour(keyText);
  async function saveToPasswords() {
    try {
      const Credential = (window as unknown as { PasswordCredential: new (data: { id: string; password: string; name: string }) => Credential }).PasswordCredential;
      // A separate entry, so the account password in the password manager stays as it is.
      await navigator.credentials.store(new Credential({ id: t("privacy.protectionPasswordsAccount", { email }), password: keyText, name: t("privacy.protectionPasswordsName") }));
    } catch {
      notify(t("privacy.protectionPasswordsFailed"));
    }
  }
  function download() {
    const url = URL.createObjectURL(recoveryKeyPdf(keyText, email));
    const link = Object.assign(document.createElement("a"), { href: url, download: "SocialHub recovery key.pdf" }); // i18n-ignore: the PDF is an English document
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }
  return (
    <form className="recovery-save" noValidate onSubmit={(event) => { event.preventDefault(); if (ok) onDone(); }} data-component="RecoveryKeySave">
      <p className="security-key" aria-label={t("onboarding.recoveryKey")}><code>{keyText}</code></p>
      <p>{PROTECTION_COPY.savedNote}</p>
      <div className="recovery-save-actions">
        {canSaveToPasswords() ? <button type="button" className="button outline" onClick={() => void saveToPasswords()}>{PROTECTION_COPY.saveToPasswords}</button> : null}
        <button type="button" className="button outline" onClick={download}>{PROTECTION_COPY.downloadPdf}</button>
        <button type="button" className="button outline" onClick={() => void navigator.clipboard?.writeText(keyText).then(() => notify(t("privacy.protectionCopied")), () => {})}>{PROTECTION_COPY.copy}</button>
      </div>
      <label className="privacy-field" htmlFor={id}><span>{PROTECTION_COPY.confirmLabel}</span>
        <input id={id} autoComplete="off" autoCapitalize="characters" spellCheck={false} maxLength={4} value={typed}
          aria-describedby={`${id}-note`} onChange={(e) => setTyped(e.currentTarget.value)} /></label>
      <p id={`${id}-note`} className="privacy-small">{PROTECTION_COPY.confirmNote}</p>
      <div className="privacy-actions">
        <button type="submit" className="button primary" disabled={!ok}>{PROTECTION_COPY.confirmDone}</button>
      </div>
    </form>
  );
}

/** Passkeys sync through iCloud Keychain on Apple and Google Password Manager in Chrome. */
export function passkeyFirst() {
  if (typeof window === "undefined" || !("PublicKeyCredential" in window)) return false;
  const ua = navigator.userAgent;
  return /Chrome\/|Chromium\//.test(ua) || (/Safari\//.test(ua) && /Apple/.test(navigator.vendor));
}

/** The in-chat recommendation to create a recovery key. */
export function ProtectAccountCard({ onPrimary, onDismiss }: { onPrimary: () => void; onDismiss: () => void }) {
  const id = useId();
  return (
    <section className="notification-ask protect-card" data-inline=""
      aria-labelledby={`${id}-title`} aria-describedby={`${id}-body`} data-component="ProtectAccountCard">
      <span className="notification-ask-icon" aria-hidden="true">
        <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d="M12 3 5 6v5c0 4.5 3 8.3 7 10 4-1.7 7-5.5 7-10V6z" /><path d="m9 12 2 2 4-4" /></svg>
      </span>
      <div className="notification-ask-text">
        <h2 id={`${id}-title`}>{t("privacy.recoveryPromptTitle")}</h2>
        <p id={`${id}-body`}>{t("privacy.recoveryPromptBody")}</p>
      </div>
      <div className="notification-ask-actions">
        <button type="button" className="button outline" onClick={onDismiss}>{PROTECT_COPY.notNow}</button>
        <button type="button" className="button primary" onClick={onPrimary}>{t("privacy.recoveryPromptAction")}</button>
      </div>
    </section>
  );
}

/**
 * Passkey first (Apple, Chrome), recovery key second. `signOut`: asked before signing out of an
 * unprotected account, with "Sign out anyway".
 */
export function ProtectAccountDialog({ security, email, onClose, onProtected, signOut, recoveryOnly = false }: {
  security: SecurityBackend;
  email: string;
  onClose: () => void;
  onProtected: () => void;
  signOut?: () => void;
  recoveryOnly?: boolean;
}) {
  const [key, setKey] = useState<string | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [confirming, setConfirming] = useState<null | (() => Promise<void>)>(null);
  async function attempt(change: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await change();
    } catch (failure) {
      if (String((failure as Error)?.message).includes("reauthentication_required")) setConfirming(() => change);
      else setError(errorText(failure));
    } finally {
      setBusy(false);
    }
  }
  const addPasskey = () => attempt(async () => {
    await security.addPasskey();
    notify(t("onboarding.passkeyAdded"));
    onProtected();
  });
  const createKey = () => attempt(async () => setKey(await security.createRecoveryKey()));
  const options = [
    <button key="passkey" type="button" className={`protect-option ${passkeyFirst() ? "first" : ""}`} disabled={busy} onClick={() => void addPasskey()}>
      <strong>{PROTECT_COPY.passkeyTitle}</strong><small>{PROTECT_COPY.passkeyNote}</small>
    </button>,
    <button key="key" type="button" className={`protect-option ${passkeyFirst() ? "" : "first"}`} disabled={busy} onClick={() => void createKey()}>
      <strong>{PROTECT_COPY.recoveryTitle}</strong><small>{PROTECT_COPY.recoveryNote}</small>
    </button>,
  ];
  const title = signOut ? PROTECT_COPY.signOutTitle : recoveryOnly ? t("privacy.recoveryPromptTitle") : PROTECT_COPY.dialogTitle;
  return (
    <Modal className="privacy-dialog protect-dialog" aria-label={key ? PROTECTION_COPY.savedTitle : title} onClose={busy ? undefined : onClose} data-component="ProtectAccountDialog">
      {key ? <>
        <h2>{PROTECTION_COPY.savedTitle}</h2>
        <RecoveryKeySave keyText={key} email={email} onDone={() => { notify(PROTECT_COPY.done); onProtected(); }} />
      </> : <>
        <h2>{title}</h2>
        <p>{signOut ? PROTECT_COPY.signOutBody : recoveryOnly ? t("privacy.recoveryPromptBody") : PROTECT_COPY.body}</p>
        <div className="protect-options">{recoveryOnly ? options[1] : passkeyFirst() ? options : [...options].reverse()}</div>
        {error ? <p className="privacy-error" role="alert">{error}</p> : null}
        <div className="privacy-actions">
          {signOut ? <button type="button" className="button outline" onClick={signOut}>{PROTECT_COPY.signOutAnyway}</button>
            : <button type="button" className="button outline" onClick={onClose}>{PROTECT_COPY.notNow}</button>}
        </div>
      </>}
      {confirming ? <ReauthLazy security={security} onClose={() => setConfirming(null)} onDone={() => {
        const change = confirming;
        setConfirming(null);
        void attempt(change);
      }} /> : null}
    </Modal>
  );
}

/** Tests keep the card away unless they ask for it (it floats over other flows). */
const cardOff = () => {
  if (!import.meta.env?.VITE_SOCIALHUB_TEST) return false;
  try {
    return localStorage.getItem("socialhub-test-protect-card") !== "1";
  } catch {
    return true;
  }
};

/** Claim the recommendation only from an open chat. Server claims are shared by all devices. */
export function ProtectAccountHost({ messageCount }: { messageCount: number }) {
  const security = backend().security;
  const mode = security?.mode();
  const blocked = !!notificationAsk.card;
  const [email, setEmail] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const done = useRef(false);
  const checking = useRef(false);
  useEffect(() => {
    if (mode !== "account" || blocked || cardOff()) return;
    const check = () => {
      if (done.current || checking.current || recoveryPromptDeferred(latestNotificationPrompt())) return;
      checking.current = true;
      void core<{ show: boolean; email?: string }>("recovery_prompt_claim").then((result) => {
        if (result.show) {
          done.current = true;
          setEmail(result.email ?? "");
        }
      }).catch(() => {}).finally(() => { checking.current = false; });
    };
    void check();
    const timer = setInterval(check, 60_000);
    return () => clearInterval(timer);
  }, [mode, blocked, messageCount]);
  if (mode !== "account" || email === null || !security) return null;
  const close = () => {
    setEmail(null);
    setOpen(false);
  };
  if (open) return <ProtectAccountDialog recoveryOnly security={security} email={email} onClose={close} onProtected={close} />;
  return blocked ? null : <ProtectAccountCard onPrimary={() => setOpen(true)} onDismiss={close} />;
}

/** Previews and proof (`/dev/preview/AccountProtection`): the card, the dialog, the sign-out ask, a new key. */
export default function AccountProtectionPreview({ view, security }: { view: "card" | "dialog" | "sign-out" | "recovery-key" | "recovery-prompt"; security: SecurityBackend }) {
  const [shown, setShown] = useState<typeof view | null>(view);
  if (!shown) return <p role="status">{PROTECTION_COPY.protected}</p>;
  if (shown === "card") return <ProtectAccountCard onPrimary={() => setShown("recovery-prompt")} onDismiss={() => setShown(null)} />;
  if (shown === "recovery-key") return (
    <div className="privacy-dialog" style={{ maxWidth: 440, margin: "16px auto", padding: 16 }}>
      <h2>{PROTECTION_COPY.savedTitle}</h2>
      <RecoveryKeySave keyText="7K3M-Q9XA-2PRT-W8CD-5HNE-V4JB-6YFG-ZT2K-M8QS-3DXW-P7RA-9CVE-4HJN" email="you@example.org" onDone={() => notify(PROTECT_COPY.done)} />
    </div>
  );
  return <ProtectAccountDialog recoveryOnly={shown === "recovery-prompt"} security={security} email="you@example.org" onClose={() => setShown("card")} onProtected={() => setShown(null)}
    signOut={shown === "sign-out" ? () => notify(t("privacy.signedOut")) : undefined} />;
}
