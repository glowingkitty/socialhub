import type { InkStroke } from "#lib/drawing";
/**
 * Sign-in, signup, device linking and the account sheet of the hidden real-backend test build.
 * Every step calls the shared core in the worker (`real.ts`); this file only owns forms,
 * presentation state and the browser APIs (WebAuthn, QR rendering, clipboard).
 */
import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import QRCode from "qrcode";
import Modal from "../Modal";
import { GuestAccount, type GuestAccountTab, type OpenGuestAccount } from "./guest";
import { useStore } from "../store";
import { ContactImportFlow } from "../pages/SignalImportPage";
import ProfilePhotosStep from "../components/ProfilePhotosStep";
import LockdownSheet from "../components/LockdownSheet";
import AppLockPinSheet from "../components/AppLockPinSheet";
import { needsAppCode } from "../app-lock";
import { lockdownState, setLockdown } from "../lockdown";
import ProfileBackgroundsEditor from "../components/ProfileBackgroundsEditor";
import ProfileInterestsStep from "../components/ProfileInterestsStep";
import PasswordStrength, { passwordProblem } from "../components/PasswordStrength";
import ContactDiscoveryConsent from "../components/ContactDiscoveryConsent";
import { privateNameProblem } from "../components/PrivateNameField";
import { backend } from ".";
import { useProfileImagePicker, type ProfileImageKind } from "../profile-images";
import type { CropPoint } from "../profile-crop";
import { notify, personById } from "../demo";
import { adoptStatus, answerUseHere, claimDevice, core, deviceLock, enrollPasskey, parsePairLink, passkeyLogin, recoverUsingPasskey, refreshConnections, refreshFeed, session, signOut, syncNow, useHere } from "./real";
import type { CoreConnection, CorePerson, CoreStatus } from "./types";
import { dismissLocalProfile, localProfile, normalizeUsername, setLocalUsername, usernameProblem } from "../local-profile";
import { plusSignup, startPlusSignup } from "../plus-signup";
import { devicePause } from "../device-pause";
import { DevicePausedHost } from "../components/PlusEndedSheet";
import { nextSignupStep, signupPhotos, signupProgress } from "../signup-steps";
import { accountSheet } from "./account-sheet";
import { ReauthDialog } from "../components/SecuritySettings";
import { ProtectAccountDialog, RecoveryKeySave } from "../components/AccountProtection";
import { isProtected } from "../protect-account";
import { t } from "#lib/i18n";
import type { PlainMessageKey } from "./errors";
import { formatTime } from "#lib/i18n/format";
import "./AccountGate.css";


type UsernameCheck = { valid: boolean; available: boolean; suggestions: string[] };
/**
 * Signup username (public; guests have none, 30 Nov 2026): empty, or the local username of a
 * guest from before then. Global uniqueness is checked while
 * typing (and again by the server), with free alternatives to pick when it is taken.
 */
function UsernameField({ value, onChange, check }: { value: string; onChange: (value: string) => void; check: UsernameCheck | null }) {
  const problem = value ? usernameProblem(value) : "";
  return (
    <div className="ag-username">
      <Field label={t("onboarding.username")} autoComplete="username" autoCapitalize="none" spellCheck={false} required value={value}
        aria-invalid={!!problem || check?.available === false} aria-describedby="ag-username-status"
        onChange={(e) => onChange(normalizeUsername(e.target.value))} />
      <p id="ag-username-status" className={problem || check?.available === false ? "ag-error" : "ag-note"} aria-live="polite">
        {problem ? problem : !check ? "" : check.available ? t("onboarding.usernameAvailable", { username: value }) : t("onboarding.usernameUnavailable", { username: value })}
      </p>
      {check && !check.available && check.suggestions.length ? (
        <div className="ag-suggestions" role="group" aria-label={t("onboarding.a11yUsernameSuggestions")}>
          {check.suggestions.map((name) => (
            <button key={name} type="button" className="button outline" onClick={() => onChange(name)}>{name}</button>
          ))}
        </div>
      ) : null}
    </div>
  );
}
function useUsernameCheck(value: string) {
  const [check, setCheck] = useState<UsernameCheck | null>(null);
  useEffect(() => {
    setCheck(null);
    if (!value || usernameProblem(value)) return;
    let active = true;
    const timer = setTimeout(() => {
      void core<UsernameCheck>("username_check", { username: value }).then((result) => { if (active) setCheck(result); }, () => {});
    }, 300);
    return () => { active = false; clearTimeout(timer); };
  }, [value]);
  return check;
}

/**
 * Core error codes → short sentences (`errors.*`, the same keys as the Apple app's
 * `CoreErrors.account`); unknown codes are shown as they are.
 */
const ACCOUNT_ERRORS: Record<string, PlainMessageKey> = {
  "invalid_verification": "errors.invalidVerification",
  wrong_password: "errors.wrongPassword",
  too_many_attempts: "errors.tooManyAttempts",
  passkey_unavailable: "errors.passkeyUnavailable",
  passkey_cancelled: "errors.passkeyCancelled",
  passkey_prf_unavailable: "errors.passkeyPrfUnavailable",
  passkey_setup_incomplete: "errors.passkeySetupIncomplete",
  passkey_unknown: "errors.passkeyUnknown",
  passkey_verification_failed: "errors.passkeyVerificationFailed",
  password_too_short: "errors.passwordTooShort",
  password_too_common: "onboarding.passwordStrengthCommon",
  password_too_long: "errors.passwordTooLong",
  invalid_migration_code: "errors.invalidMigrationCode",
  invalid_credentials: "errors.invalidCredentials",
  invalid_authenticator_code: "errors.invalidAuthenticatorCode",
  login_expired: "errors.loginExpired",
  no_recovery_key: "errors.recoveryFailed",
  account_not_found: "errors.recoveryFailed",
  invalid_recovery_key: "errors.invalidRecoveryKey",
  wrong_recovery_key: "errors.invalidRecoveryKey",
  invalid_backup_code: "errors.invalidBackupCode",
  invalid_reset_challenge: "errors.resetExpired",
  no_recovery_passkey: "errors.noRecoveryPasskey",
  email_already_registered: "errors.emailAlreadyRegistered",
  guest_data_requires_signup: "errors.guestDataRequiresSignup",
  username_taken: "errors.usernameTakenPickAnother",
  invalid_username: "errors.invalidUsername",
  guest_signup_full: "errors.guestsFull", // before signup_full, which it contains
  signup_full: "errors.signupFull",
  signup_email_not_allowed: "errors.signupEmailNotAllowed",
  signup_email_domain_not_allowed: "errors.signupEmailDomainNotAllowed",
  transport_failed: "errors.serverUnreachable",
  locked_elsewhere: "errors.lockedElsewhere",
};
function message(error: unknown) {
  const raw = error instanceof Error ? error.message : String(error);
  for (const [code, key] of Object.entries(ACCOUNT_ERRORS)) if (raw.includes(code)) return t(key);
  return raw;
}

function useBusy() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function run(task: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      // Every step here opens or writes the device state: own it first ("Use here" if another
      // live tab has it). Opening it here may already sign in, which makes the step moot.
      if (await claimDevice()) return;
      await task();
    } catch (e) {
      // Declined "Use here": nothing happened, nothing to report.
      if (!String((e as Error)?.message ?? e).includes("locked_elsewhere")) setError(message(e));
    } finally {
      setBusy(false);
    }
  }
  return { busy, error, run, setError };
}

function Field({ label, ...props }: { label: string } & React.InputHTMLAttributes<HTMLInputElement>) {
  return (
    <label className="ag-field">
      <span>{label}</span>
      <input {...props} />
    </label>
  );
}

/** A plausible address (the server answers the same for every address; docs/specs/login.md). */
const emailLooksValid = (value: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value.trim());

/**
 * Log in (docs/specs/login.md): a passkey (no email needed), or email + password. The password
 * field is always there; the second step (email code or authenticator) appears only after a
 * correct password, so the form never shows whether an address has an account.
 */
export function LogIn() {
  const { busy, error, run, setError } = useBusy();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [step, setStep] = useState<null | "email_code" | "authenticator">(null);
  const [code, setCode] = useState("");
  const [migration, setMigration] = useState(false);
  const [recovering, setRecovering] = useState(false);
  if (recovering) return <Recover initialEmail={email} onBack={() => setRecovering(false)} />;
  function migrate(method: "email" | "authenticator") {
    void run(async () => {
      const result = await core<{ step: "email_code" | "authenticator" }>("password_login_migrate", {
        email: email.trim(), password, method,
      });
      setStep(result.step);
      setCode("");
    });
  }
  function submit(event: FormEvent) {
    event.preventDefault();
    if (step) {
      if (!/^\d{6}$/.test(code.trim())) return;
      void run(async () => adoptStatus(await core<CoreStatus>("password_login_code", { code: code.trim() })));
      return;
    }
    if (!emailLooksValid(email)) return setError(t("onboarding.enterValidEmail"));
    if (!password) return;
    void run(async () => {
      const result = await core<CoreStatus | { step: "email_code" | "authenticator" }>("password_login", { email: email.trim(), password });
      if ("step" in result) {
        setStep(result.step);
        setCode("");
      } else adoptStatus(result);
    });
  }
  if (step) return (
    <form className="ag-form" onSubmit={submit} aria-label={t("onboarding.logIn")}>
      <p className="ag-note">{step === "email_code"
        ? migration
          ? t("onboarding.migrationCodeSent", { email: email.trim() })
          : t("onboarding.loginCodeSent", { email: email.trim() })
        : t("onboarding.enterAuthenticatorCode")}</p>
      <Field label={step === "email_code" ? t("onboarding.emailCodeLabel") : t("onboarding.authenticatorCodeLabel")} inputMode="numeric" autoComplete="one-time-code"
        maxLength={6} required autoFocus value={code} onChange={(e) => setCode(e.target.value.replace(/[^0-9]/g, ""))} />
      <button className="button primary" disabled={busy || code.length !== 6}>{t("onboarding.logIn")}</button>
      {step === "email_code" ? <button type="button" className="button outline" disabled={busy}
        onClick={() => void run(async () => { await core("password_login_resend"); notify(migration ? t("onboarding.newCodeCheckEmail") : t("onboarding.newCodeSent")); })}>{t("onboarding.sendNewCode")}</button> : null}
      <button type="button" className="ag-link" onClick={() => { setStep(null); setMigration(false); setCode(""); setError(""); }}>{t("onboarding.startOver")}</button>
      {step === "authenticator" ? <button type="button" className="ag-link" onClick={() => setRecovering(true)}>{t("onboarding.lostAuthenticator")}</button> : null}
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </form>
  );
  if (migration) return (
    <div className="ag-form" aria-label={t("onboarding.olderAccount")}>
      <p className="ag-note">{t("onboarding.olderAccountNote")}</p>
      <button type="button" className="button outline" disabled={busy} onClick={() => migrate("email")}>{t("onboarding.emailMeCode")}</button>
      <button type="button" className="button outline" disabled={busy} onClick={() => migrate("authenticator")}>{t("onboarding.useAuthenticatorCode")}</button>
      <button type="button" className="ag-link" onClick={() => { setMigration(false); setError(""); }}>{t("onboarding.backToLogIn")}</button>
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </div>
  );
  return (
    <form className="ag-form" onSubmit={submit} aria-label={t("onboarding.logIn")} noValidate>
      <button type="button" className="button primary" disabled={busy} onClick={() => void run(() => passkeyLogin())}>
        {t("onboarding.logInWithPasskey")}
      </button>
      <p className="ag-or" aria-hidden="true"><span>{t("onboarding.or")}</span></p>
      <Field label={t("onboarding.email")} type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
      <Field label={t("onboarding.password")} type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
      <button className="button outline" disabled={busy || !email.trim() || !password}>{busy ? t("onboarding.loggingIn") : t("onboarding.logInWithPassword")}</button>
      <button type="button" className="ag-link" onClick={() => setRecovering(true)}>{t("onboarding.forgotPassword")}</button>
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
      {error === t("errors.invalidCredentials") ? (
        <button type="button" className="ag-link" onClick={() => { setMigration(true); setError(""); }}>{t("onboarding.olderAccount")}</button>
      ) : null}
    </form>
  );
}

/**
 * Forgotten password with the recovery key: email → code → key + new password. The code is
 * only sent when the address has a recovery key; the screen reads the same either way.
 */
export function Recover({ initialEmail, onBack, authenticatorOnly = false }: {
  initialEmail: string; onBack: () => void; authenticatorOnly?: boolean;
}) {
  const { busy, error, run, setError } = useBusy();
  const [email, setEmail] = useState(initialEmail);
  const [verification, setVerification] = useState("");
  const [code, setCode] = useState("");
  const [key, setKey] = useState("");
  const [authenticator, setAuthenticator] = useState("");
  const [password, setPassword] = useState("");
  const [repeat, setRepeat] = useState("");
  const [newKey, setNewKey] = useState<{ key: string; status: CoreStatus } | null>(null);
  if (newKey) return (
    <div className="ag-form" aria-label={t("onboarding.newRecoveryKeyTitle")}>
      <p className="ag-note">{t("onboarding.recoveredNote")}</p>
      <RecoveryKeySave keyText={newKey.key} email={email.trim()} onDone={() => adoptStatus(newKey.status)} />
    </div>
  );
  function submit(event: FormEvent) {
    event.preventDefault();
    if (!verification) {
      if (!emailLooksValid(email)) return setError(t("onboarding.enterValidEmail"));
      void run(async () => setVerification((await core<{ verification_id: string }>("recover_email_code", { email: email.trim() })).verification_id));
      return;
    }
    if (password !== repeat) return setError(t("onboarding.passwordsDontMatch"));
    void run(async () => {
      const problem = await passwordProblem(password);
      if (problem) return setError(problem);
      if (authenticatorOnly) {
        const status = await core<CoreStatus>("recover_authenticator", {
          verification_id: verification, code: code.trim(), authenticator_code: authenticator.trim(), password,
        });
        adoptStatus(status);
        notify(t("settings.securityPasswordChanged"));
        onBack();
        return;
      }
      const result = await core<CoreStatus & { recovery_key?: string }>("recover", {
        email: email.trim(), verification_id: verification, code: code.trim(), recovery_key: key, password,
      });
      if (result.recovery_key) setNewKey({ key: result.recovery_key, status: result });
      else adoptStatus(result);
    });
  }
  function usePasskey() {
    if (password !== repeat) return setError(t("onboarding.passwordsDontMatch"));
    void run(async () => {
      const problem = await passwordProblem(password);
      if (problem) return setError(problem);
      await recoverUsingPasskey(email.trim(), verification, code.trim(), password);
    });
  }
  return (
    <form className="ag-form" onSubmit={submit} aria-label={t(authenticatorOnly ? "onboarding.resetWithAuthenticator" : "onboarding.recoverTitle")} noValidate>
      <p className="ag-note">{verification
        ? t("onboarding.recoverCodeSent", { email: email.trim() })
        : t(authenticatorOnly ? "onboarding.recoverLinkedDevice" : "onboarding.recoverIntro")}</p>
      <Field label={t("onboarding.email")} type="email" autoComplete="username" required disabled={authenticatorOnly || !!verification} value={email} onChange={(e) => setEmail(e.target.value)} />
      {verification ? <>
        <Field label={t("onboarding.emailCodeLabel")} inputMode="numeric" autoComplete="one-time-code" maxLength={6} required value={code}
          onChange={(e) => setCode(e.target.value.replace(/[^0-9]/g, ""))} />
        {authenticatorOnly ? <Field label={t("onboarding.authenticatorCodeLabel")} inputMode="numeric"
          autoComplete="off" maxLength={6} required value={authenticator}
          onChange={(event) => setAuthenticator(event.target.value.replace(/[^0-9]/g, ""))} />
          : <Field label={t("onboarding.recoveryKeyOrBackupCode")} autoComplete="off" autoCapitalize="characters"
            spellCheck={false} required value={key} onChange={(event) => setKey(event.target.value)} />}

        <Field label={t("onboarding.newPassword")} type="password" autoComplete="new-password" minLength={12} required value={password} onChange={(e) => setPassword(e.target.value)} />
        <PasswordStrength password={password} />
        <Field label={t("onboarding.confirmPassword")} type="password" autoComplete="new-password" required value={repeat} onChange={(e) => setRepeat(e.target.value)} />
        <button className="button primary" disabled={busy || code.length !== 6 || (authenticatorOnly ? authenticator.length !== 6 : !key.trim()) || !password}>{t("onboarding.recoverAccount")}</button>
        {!authenticatorOnly && typeof PublicKeyCredential !== "undefined" ? (
          <button type="button" className="button outline" disabled={busy || code.length !== 6 || !password} onClick={usePasskey}>{t("onboarding.recoverWithPasskey")}</button>
        ) : null}
        <button type="button" className="ag-link" disabled={busy} onClick={() => void run(async () => {
          const sent = await core<{ verification_id: string }>("recover_email_code", { email: email.trim() });
          setVerification(sent.verification_id);
          setCode("");
        })}>{t("onboarding.sendNewCode")}</button>
        {!authenticatorOnly ? <><p className="ag-note">{t("onboarding.recoverLinkedDevice")}</p>
          <p className="ag-note">{t("onboarding.recoveryUnavailable")}</p></> : null}
      </> : <button className="button primary" disabled={busy || !email.trim()}>{t("onboarding.sendCode")}</button>}
      <button type="button" className="ag-link" onClick={onBack}>{t(authenticatorOnly ? "common.cancel" : "onboarding.backToLogIn")}</button>
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </form>
  );
}

/** `plus`: on the way to Plus, payment follows (`PlusSignupHost`). */
export function SignUp({ plus }: { plus?: boolean }) {
  const { busy, error, run, setError } = useBusy();
  const [email, setEmail] = useState("");
  const [verification, setVerification] = useState("");
  const [code, setCode] = useState("");
  const [username, setUsername] = useState(localProfile.username);
  const [password, setPassword] = useState("");
  const [repeat, setRepeat] = useState("");
  const [contactDiscovery, setContactDiscovery] = useState(false);
  const check = useUsernameCheck(verification ? username : "");
  function submit(e: FormEvent) {
    e.preventDefault();
    if (busy) return;
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())) {
      setError(t("onboarding.enterValidEmail"));
      return;
    }
    if (verification) {
      const problem = !/^\d{6}$/.test(code.trim()) ? t("onboarding.enterEmailCode")
        : usernameProblem(username) || (check?.available === false ? t("onboarding.chooseAvailableUsername") : "")
        || (password !== repeat ? t("onboarding.passwordsDontMatch") : "");
      if (problem) {
        setError(problem);
        return;
      }
    }
    if (!verification)
      void run(async () => {
        const r = await core<{ verification_id: string }>("email_code", { email: email.trim() });
        setVerification(r.verification_id);
      });
    else void run(async () => {
      const problem = await passwordProblem(password);
      if (problem) return setError(problem);
      if (session.phase === "guest") {
        const prepared = await core<CoreStatus>("signup_prepare", { password });
        if (!prepared.anonymous) {
          if (plus) startPlusSignup();
          adoptStatus(prepared);
          return;
        }
      }
      const status = await core<CoreStatus>("signup", { email: email.trim(), username, password, verification_id: verification, code: code.trim(), contact_discovery: contactDiscovery });
      if (plus && !status.anonymous) startPlusSignup();
      if (!status.anonymous) signupPhotos.step = nextSignupStep("account");
      adoptStatus(status);
      setLocalUsername(username);
    });
  }
  return (
    <form className="ag-form" onSubmit={submit} aria-label={t("onboarding.signUp")} noValidate>
      <Field label={t("onboarding.email")} type="email" autoComplete="email" required readOnly={!!verification} value={email} onChange={(e) => setEmail(e.target.value)} />
      {plus && !verification ? <p className="ag-note">{t("billing.plusEmailNote")}</p> : null}
      {verification ? (
        <>
          <p className="ag-note">{t("onboarding.signupCodeSent", { email })}</p>
          <Field label={t("onboarding.emailCodeLabel")} inputMode="numeric" autoComplete="one-time-code" required value={code} onChange={(e) => setCode(e.target.value)} />
          <p className="ag-note">{t("onboarding.signupChooseUsername")}</p>
          <UsernameField value={username} onChange={setUsername} check={check} />
          <Field label={t("onboarding.password")} type="password" autoComplete="new-password" minLength={12} required value={password} onChange={(e) => setPassword(e.target.value)} />
          <PasswordStrength password={password} />
          <Field label={t("onboarding.confirmPassword")} type="password" autoComplete="new-password" required value={repeat} onChange={(e) => setRepeat(e.target.value)} />
          <ContactDiscoveryConsent initialEnabled={contactDiscovery} onChange={setContactDiscovery} disabled={busy} />
        </>
      ) : null}
      {verification ? <button type="button" className="button outline" disabled={busy}
        onClick={() => { setVerification(""); setCode(""); setPassword(""); setRepeat(""); setContactDiscovery(false); setError(""); }}>{t("onboarding.changeEmail")}</button> : null}
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
      <button className="button primary" disabled={busy}>{verification ? t("onboarding.createAccount") : t("onboarding.sendCode")}</button>
      {plus ? <p className="ag-note">{t("billing.plusEmailPay")}</p> : null}
    </form>
  );
}

/**
 * One signup step, wired to the core: the private name (required, saved end-to-end encrypted in
 * the private profile) with the required private photo, then the optional public photo (each
 * photo is checked once, then saved).
 */
function SignupPhotoStep({ kind, onNext }: { kind: ProfileImageKind; onNext: () => void }) {
  const picker = useProfileImagePicker(kind);
  // The private name entered as a guest is kept (it is already in the private profile), editable.
  const [name, setName] = useState(localProfile.name);
  const [nameError, setNameError] = useState("");
  const [saving, setSaving] = useState(false);
  const [sheet, setSheet] = useState(false);
  const [choosePin, setChoosePin] = useState(false);
  useStore();
  const lockdown = lockdownState.on;
  // Your own profile as it stands: the step shows it taking shape in the real profile header.
  const person = personById("me");
  const pickerProps = { person, state: picker.state, step: signupProgress(kind), onChoose: (file: File) => void picker.choose(file),
    onSave: (point?: CropPoint, strokes?: InkStroke[]) => void picker.save(point, strokes), onRemove: () => void picker.remove(), onCancel: picker.reset };
  if (kind === "public") return <ProfilePhotosStep kind="public" {...pickerProps} onSkip={onNext} onContinue={onNext} />;
  async function saveName() {
    // Lockdown waives the private name and face photo (docs/specs/lockdown.md LD-2).
    if (!lockdown && !backend().profileImages?.current("private")) return;
    const problem = privateNameProblem(name, !lockdown);
    if (problem) return setNameError(problem);
    if (lockdown && !name.trim()) return onNext();
    const api = backend().sharedProfile;
    setSaving(true);
    try {
      await api?.setName(name.trim());
      onNext();
    } catch (error) {
      setNameError(message(error));
    } finally {
      setSaving(false);
    }
  }
  return (
    <>
      <ProfilePhotosStep kind="private" {...pickerProps} name={name} nameError={nameError} saving={saving} lockdown={lockdown}
        onRatherNot={() => setSheet(true)}
        onNameChange={(value) => { setName(value); setNameError(""); }} onContinue={() => void saveName()} />
      {sheet ? <LockdownSheet mode="on" onClose={() => setSheet(false)}
        onConfirm={(places) => void setLockdown(true, places).then(() => { setSheet(false); setChoosePin(needsAppCode()); }, () => notify(t("privacy.lockdownSaveFailed")))} /> : null}
      {choosePin ? <AppLockPinSheet after={0} lead={t("privacy.lockdownCodeLead")} onClose={() => setChoosePin(false)} /> : null}
    </>
  );
}
/** The optional backgrounds step (private and public), after the profile pictures. */
function SignupBackgroundStep({ onNext }: { onNext: () => void }) {
  useStore();
  const progress = signupProgress("background");
  const any = !!backend().profileBackgrounds?.current("private") || !!backend().profileBackgrounds?.current("public");
  return (
    <div className="profile-photos-step" data-component="ProfilePhotosStep">
      <p className="pps-progress" data-component="ProfilePhotosStep">{t("onboarding.stepOptional", { index: progress.index, total: progress.total })}</p>
      <h2 id="profile-photos-title" data-component="ProfilePhotosStep">{t("onboarding.backgroundTitle")}</h2>
      <p className="pps-lead" data-component="ProfilePhotosStep">{t("onboarding.backgroundLead")}</p>
      <ProfileBackgroundsEditor />
      <p className="pps-later" data-component="ProfilePhotosStep">{t("onboarding.backgroundLater")}</p>
      <div className="pps-actions" data-component="ProfilePhotosStep">
        <button type="button" className={any ? "button primary" : "button outline"} onClick={onNext} data-component="ProfilePhotosStep">{any ? t("common.continue") : t("onboarding.skipForNow")}</button>
      </div>
    </div>
  );
}
function SignupPhotos() {
  const step = signupPhotos.step;
  if (!step) return null;
  const next = () => (signupPhotos.step = nextSignupStep(step));
  if (step === "people") return (
    <Modal className="ag-card ag-guest-dialog ag-photos-dialog" aria-labelledby="signal-import-title" onClose={next}>
      <ContactImportFlow onboarding onClose={next} />
    </Modal>
  );
  return (
    <Modal className="ag-card ag-guest-dialog ag-photos-dialog" aria-labelledby={step === "interests" ? "profile-interests-title" : "profile-photos-title"} onClose={step === "private" ? undefined : () => (signupPhotos.step = null)}>
      {step === "interests"
        ? <ProfileInterestsStep step={signupProgress("interests")} onDone={next} />
        : step === "background"
          ? <SignupBackgroundStep onNext={next} />
          : <SignupPhotoStep key={step} kind={step} onNext={next} />}
    </Modal>
  );
}

/** This device shows a link/QR; a signed-in device approves it; then a local password. */
function LinkDevice() {
  const { busy, error, run } = useBusy();
  const [pair, setPair] = useState<{ url: string; code: string } | null>(null);
  const [qr, setQr] = useState("");
  const [approved, setApproved] = useState(false);
  const [password, setPassword] = useState("");
  useEffect(() => {
    if (!pair || approved) return;
    const timer = setInterval(() => {
      void core<{ approved: boolean }>("pairing_poll").then((r) => r.approved && setApproved(true), () => {});
    }, 1500);
    return () => clearInterval(timer);
  }, [pair, approved]);
  function start() {
    void run(async () => {
      const p = await core<{ url: string; code: string }>("pairing_start");
      setPair(p);
      setQr(await QRCode.toDataURL(p.url, { margin: 1, width: 240 }));
    });
  }
  function finish(e: FormEvent) {
    e.preventDefault();
    void run(async () => adoptStatus(await core<CoreStatus>("pairing_finish", { password })));
  }
  if (!pair)
    return (
      <div className="ag-form">
        <p className="ag-note">{t("onboarding.linkIntro")}</p>
        {error ? <p className="ag-error" role="alert">{error}</p> : null}
        <button className="button primary" disabled={busy} onClick={start}>{t("onboarding.showLink")}</button>
      </div>
    );
  if (!approved)
    return (
      <div className="ag-form ag-pair">
        <img src={qr} alt={t("onboarding.a11yLinkQr")} width={240} height={240} />
        <p className="ag-note">{t("onboarding.linkScanNote")}</p>
        <code className="ag-code" aria-label={t("onboarding.a11yMatchCode")}>{pair.code}</code>
        <input readOnly aria-label={t("onboarding.a11yLinkUrl")} value={pair.url} onFocus={(e) => e.currentTarget.select()} />
        <p className="ag-note" aria-live="polite">{t("onboarding.waitingForApproval")}</p>
      </div>
    );
  return (
    <form className="ag-form" onSubmit={finish} aria-label={t("onboarding.finishLinking")}>
      <p className="ag-note">{t("onboarding.linkApproved")}</p>
      <Field label={t("onboarding.devicePassword")} type="password" autoComplete="new-password" minLength={12} required value={password} onChange={(e) => setPassword(e.target.value)} />
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
      <button className="button primary" disabled={busy}>{t("onboarding.finishLinking")}</button>
    </form>
  );
}

function SignedOut({ initialTab, fromProfile, plus, reason, onClose }: { initialTab: GuestAccountTab; fromProfile?: boolean; plus?: boolean; reason?: string; onClose: () => void }) {
  const [tab, setTab] = useState(initialTab);
  const tabs = [
    ["signup", "onboarding.signUp"],
    ["login", "onboarding.logIn"],
    ["link", "onboarding.linkDevice"],
  ] as const;
  const titleKey = tabs.find(([id]) => id === tab)?.[1];
  const forPlus = plus && tab === "signup";
  const title = forPlus ? t("billing.plusSignUp") : titleKey ? t(titleKey) : undefined;
  return (
    <Modal className="ag-card ag-guest-dialog" aria-label={t("onboarding.a11yAccountDialog")} onClose={onClose}>
      <div className="ag-guest-heading">
        <h2>{title}</h2>
        {fromProfile ? <button className="button outline" type="button" onClick={onClose}>{t("common.back")}</button> : (
          <button className="ag-guest-close" type="button" aria-label={t("common.close")} onClick={onClose}>
            <svg width="18" height="18" viewBox="0 0 20 20" fill="none" aria-hidden="true">
              <path d="m5 5 10 10M15 5 5 15" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
            </svg>
          </button>
        )}
      </div>
      {forPlus ? null : <div className="ag-tabs" role="tablist" aria-label={t("onboarding.a11yAccountTabs")}>
        {tabs.map(([id, label]) => (
          <button key={id} type="button" role="tab" aria-label={id === "link" ? t("onboarding.linkThisDevice") : undefined} aria-selected={tab === id} onClick={() => setTab(id)}>
            {t(label)}
          </button>
        ))}
      </div>}
      {reason && tab === "signup" ? <p className="ag-note">{reason}</p> : null}
      {session.phase === "starting" ? <p role="status">{t("onboarding.openingApp")}</p>
        : session.phase === "failed" ? <p className="ag-error" role="alert">{session.error}</p>
        : tab === "login" ? <LogIn /> : tab === "signup" ? <SignUp plus={plus} /> : <LinkDevice />}
      {forPlus ? <button type="button" className="ag-link" onClick={() => setTab("login")}>{t("billing.plusHaveAccount")}</button> : null}
    </Modal>
  );
}

type PairLink = { pair_id: string; receiving_public_key: string };

function PairCodeEntry({ onApprove }: { onApprove: (link: PairLink) => void }) {
  const { busy, error, run } = useBusy();
  const [value, setValue] = useState("");
  return (
    <form className="ag-form" onSubmit={(event) => {
      event.preventDefault();
      const link = parsePairLink(value);
      if (link) onApprove(link);
      else void run(async () => onApprove(await core<PairLink>("pairing_lookup", { code: value.trim() })));
    }}>
      <Field label={t("onboarding.pairingCodeLabel")} value={value} onChange={(event) => setValue(event.target.value)} />
      {error ? <p className="ag-error" role="alert">{t("onboarding.pairingNotFound")}</p> : null}
      <button className="button outline" disabled={busy || !value.trim()}>{t("onboarding.reviewDevice")}</button>
    </form>
  );
}

/** Confirm the same match code before approving a new device. */
function ApprovePairing({ link, onDone }: { link: PairLink; onDone: () => void }) {
  const { busy, error, run } = useBusy();
  const [code, setCode] = useState("");
  useEffect(() => {
    void core<{ code: string }>("pairing_code", link).then((r) => setCode(r.code));
  }, [link.pair_id]);
  return (
    <div className="ag-dialog" role="dialog" aria-modal="true" aria-labelledby="ag-approve-title">
      <div className="ag-card">
        <h2 id="ag-approve-title">{t("onboarding.approveTitle")}</h2>
        <p className="ag-note">{t("onboarding.approveNote")}</p>
        <code className="ag-code" aria-label={t("onboarding.a11yMatchCode")}>{code}</code>
        {error ? <p className="ag-error" role="alert">{error}</p> : null}
        <div className="ag-row">
          <button className="button outline" onClick={onDone}>{t("common.cancel")}</button>
          <button
            className="button primary"
            disabled={busy || !code}
            onClick={() => void run(async () => {
              await core("pairing_approve", link);
              notify(t("onboarding.deviceApproved"));
              onDone();
            })}
          >
            {t("onboarding.approve")}
          </button>
        </div>
      </div>
    </div>
  );
}

function ConnectionsSettings() {
  const { busy, error, run } = useBusy();
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<CorePerson[]>([]);
  const [requests, setRequests] = useState<{ id: string; sender: CorePerson }[]>([]);
  const [connections, setConnections] = useState<CoreConnection[]>([]);
  const [shareHistory, setShareHistory] = useState<boolean | null>(null);

  async function refresh() {
    const [pending, accepted, settings] = await Promise.all([
      core<{ id: string; sender?: CorePerson; direction?: string }[]>("connection_requests")
        .then((rows) => rows.filter((row): row is { id: string; sender: CorePerson } => (row.direction ?? "incoming") === "incoming" && !!row.sender)),
      core<CoreConnection[]>("connections"),
      core<{ share_met_history: boolean }>("me"),
    ]);
    setRequests(pending);
    setConnections(accepted);
    setShareHistory(settings.share_met_history);
    await refreshConnections();
  }

  return (
    <details onToggle={(e) => { if (e.currentTarget.open) void run(refresh); }}>
      <summary>{t("onboarding.connectionsTitle")}</summary>
      <form className="ag-form" onSubmit={(e) => {
        e.preventDefault();
        void run(async () => {
          const { people } = await core<{ people: CorePerson[] }>("people", { query: query.trim() });
          setFound(people.filter((person) => person.id !== session.status?.account?.id));
        });
      }}>
        <Field label={t("onboarding.findByUsername")} value={query} onChange={(e) => setQuery(e.target.value)} maxLength={40} />
        <button className="button outline" disabled={busy || !query.trim()}>{t("onboarding.findPeople")}</button>
      </form>
      {found.filter(({ id }) => !connections.some(({ peer }) => peer.id === id)).map(({ id, username }) => (
        <button key={id} className="button outline" disabled={busy} onClick={() => void run(async () => {
          await core("connection_request", { id });
          setFound((people) => people.filter((person) => person.id !== id));
          notify(t("onboarding.requestSent", { username }));
        })}>{t("onboarding.connectWith", { username })}</button>
      ))}
      {requests.map(({ id, sender }) => (
        <button key={id} className="button outline" disabled={busy} onClick={() => void run(async () => {
          await core("connection_accept", { id });
          await refresh();
        })}>{t("onboarding.acceptPerson", { username: sender.username })}</button>
      ))}
      {connections.map(({ peer, close }) => (
        <button key={peer.id} className="button outline" disabled={busy} onClick={() => void run(async () => {
          await core("connection_close", { id: peer.id, close: !close });
          await refresh();
        })}>{close ? t("onboarding.removeCloseFriend", { username: peer.username }) : t("onboarding.addCloseFriend", { username: peer.username })}</button>
      ))}
      {shareHistory !== null ? (
        <label className="ag-row">
          <input type="checkbox" checked={shareHistory} disabled={busy} onChange={(e) => {
            const checked = e.currentTarget.checked;
            void run(async () => {
              await core("history_setting", { share_met_history: checked });
              setShareHistory(checked);
            });
          }} />
          {t("onboarding.shareMetHistory")}
        </label>
      ) : null}
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </details>
  );
}

/** "2 waiting to sync · checked 3:04:05 PM" for the account sheet. */
function syncStatus() {
  const time = session.lastSync ? formatTime(session.lastSync, { timeStyle: "medium" }) : null;
  if (session.pending) return time ? t("onboarding.syncPendingChecked", { count: session.pending, time }) : t("onboarding.syncPending", { count: session.pending });
  return time ? t("onboarding.syncDoneChecked", { time }) : t("onboarding.syncDone");
}

function AccountSheet({ onClose, onApprove }: { onClose: () => void; onApprove: (link: PairLink) => void }) {
  const { busy, error, run } = useBusy();
  const status = session.status;
  // A new passkey needs a recent re-authentication (docs/specs/account-security.md).
  const [confirming, setConfirming] = useState(false);
  // Signing out of an account without a passkey or recovery key asks to protect it first.
  const [protectFirst, setProtectFirst] = useState(false);
  async function leave() {
    await signOut();
    onClose();
  }
  async function addPasskey() {
    try {
      await enrollPasskey();
    } catch (failure) {
      if (String((failure as Error)?.message).includes("reauthentication_required")) return setConfirming(true);
      throw failure;
    }
    notify(t("onboarding.passkeyAdded"));
  }
  return (
    <div className="ag-dialog" role="dialog" aria-modal="true" aria-labelledby="ag-account-title" onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div className="ag-card">
        <h2 id="ag-account-title">{t("onboarding.account")}</h2>
        <dl className="ag-facts">
          <dt>{t("onboarding.signedInAs")}</dt>
          <dd>{status?.account?.username} · {status?.email}</dd>
          <dt>{t("onboarding.contacts")}</dt>
          <dd aria-label={t("onboarding.a11ySyncStatus")}>{syncStatus()}</dd>
          {session.timings ? (
            <>
              <dt>{t("onboarding.coreLoad")}</dt>
              <dd>{t("onboarding.coreLoadTimes", { wasm: session.timings.wasm_ms, restore: session.timings.restore_ms })}</dd>
            </>
          ) : null}
        </dl>
        <button className="button outline" disabled={busy} onClick={() => void run(async () => { await syncNow(); await refreshConnections(); await refreshFeed(); })}>{t("onboarding.syncNow")}</button>
        <button className="button outline" disabled={busy} onClick={() => void run(addPasskey)}>{t("onboarding.addPasskey")}</button>
        {confirming && backend().security ? <ReauthDialog security={backend().security!} onClose={() => setConfirming(false)}
          onDone={() => { setConfirming(false); void run(addPasskey); }} /> : null}
        <ConnectionsSettings />
        {protectFirst && backend().security ? <ProtectAccountDialog security={backend().security!} email={status?.email ?? ""}
          onClose={() => setProtectFirst(false)} onProtected={() => setProtectFirst(false)}
          signOut={() => { setProtectFirst(false); void run(leave); }} /> : null}
        <PairCodeEntry onApprove={onApprove} />
        {error ? <p className="ag-error" role="alert">{error}</p> : null}
        <div className="ag-row">
          <button className="button outline" onClick={onClose}>{t("common.close")}</button>
          <button className="button primary" disabled={busy} onClick={() => void run(async () => {
            const security = backend().security;
            const protection = security?.mode() === "account" ? await security.protection().catch(() => null) : null;
            if (protection && !isProtected(protection)) return setProtectFirst(true);
            await leave();
          })}>{t("onboarding.signOut")}</button>
        </div>
      </div>
    </div>
  );
}

/** Asked by a step that needs the device while another live tab has it open. */
function UseHereDialog() {
  if (!deviceLock.asking) return null;
  return (
    <Modal className="ag-card ag-guest-dialog ag-use-here" aria-labelledby="ag-use-here-title" onClose={() => answerUseHere(false)}>
      <h2 id="ag-use-here-title">{t("onboarding.useHereTitle")}</h2>
      <p className="ag-note">{t("onboarding.useHereBody")}</p>
      <div className="ag-row">
        <button type="button" className="button outline" onClick={() => answerUseHere(false)}>{t("onboarding.notNow")}</button>
        <button type="button" className="button primary" onClick={() => answerUseHere(true)}>{t("onboarding.useHere")}</button>
      </div>
    </Modal>
  );
}

/** This tab handed the device to another one: nothing else is shown until "Use here". */
function OpenElsewhere() {
  return (
    <main className="ag-screen ag-open-elsewhere">
      <section className="ag-card" aria-labelledby="ag-elsewhere-title">
        <h1 id="ag-elsewhere-title">{t("onboarding.openElsewhereTitle")}</h1>
        <p className="ag-note">{t("onboarding.openElsewhereBody")}</p>
        <button type="button" className="button primary" disabled={deviceLock.busy} onClick={() => void useHere()}>
          {deviceLock.busy ? t("onboarding.opening") : t("onboarding.useHere")}
        </button>
      </section>
    </main>
  );
}

export default function AccountGate({ children }: { children: ReactNode }) {
  useStore();
  const sheet = accountSheet.open;
  const setSheet = (open: boolean) => { accountSheet.open = open; };
  const [guestRoute, setGuestRoute] = useState<{ tab: GuestAccountTab; fromProfile: boolean; plus?: boolean; reason?: string } | null>(null);
  const openGuestAccount: OpenGuestAccount = (tab, options) => setGuestRoute({ tab, fromProfile: options?.fromProfile ?? false, plus: options?.plus, reason: options?.reason });
  const phase = session.phase;
  useEffect(() => {
    if (phase !== "signed_in") {
      signupPhotos.step = null;
      return;
    }
    if (guestRoute?.fromProfile) dismissLocalProfile();
    setGuestRoute(null);
  }, [phase, guestRoute]);
  useEffect(() => {
    // Back from paying for Plus the page is new, and so is the profile: its steps start at the first one.
    if (phase === "signed_in" && session.ownPrivateMissing && !lockdownState.on && !signupPhotos.step) signupPhotos.step = plusSignup.pending ? nextSignupStep("account") : "private";
  }, [phase, session.ownPrivateMissing, signupPhotos.step]);
  // No username on screen (owner, 28 Nov 2026); tests and styles read the signed-in state here.
  const signedInAs = phase === "signed_in" ? session.status?.account?.username ?? "" : null;
  useEffect(() => {
    if (signedInAs === null) delete document.documentElement.dataset.signedIn;
    else document.documentElement.dataset.signedIn = signedInAs;
  }, [signedInAs]);
  const [approve, setApprove] = useState<PairLink | null>(() => parsePairLink(location.hash));
  const [enterPairCode, setEnterPairCode] = useState(() => new URLSearchParams(location.search).has("link"));
  useEffect(() => {
    const onHash = () => setApprove(parsePairLink(location.hash) ?? null);
    window.addEventListener("hashchange", onHash);
    return () => window.removeEventListener("hashchange", onHash);
  }, []);
  function closeApprove() {
    setApprove(null);
    setEnterPairCode(false);
    const url = new URL(location.href);
    if (parsePairLink(url.hash)) url.hash = "people";
    url.searchParams.delete("link");
    if (url.href !== location.href) history.replaceState(null, "", url);
  }
  if (session.phase === "passive") return <OpenElsewhere />;
  // Back from paying here, the app itself finishes it (PlusSignupHost).
  if (devicePause.on && !plusSignup.pending && (session.phase === "starting" || session.phase === "signed_in")) return <DevicePausedHost />;
  if (session.phase !== "signed_in")
    return (
      <GuestAccount.Provider value={openGuestAccount}>
        {children}
        <UseHereDialog />
        {guestRoute || approve || enterPairCode ? (
          <SignedOut key={guestRoute?.tab ?? "login"} initialTab={guestRoute?.tab ?? "login"} fromProfile={guestRoute?.fromProfile} plus={guestRoute?.plus} reason={guestRoute?.reason} onClose={() => {
            setGuestRoute(null);
            if (approve || enterPairCode) closeApprove();
          }} />
        ) : null}
      </GuestAccount.Provider>
    );
  return (
    <>
      {children}
      {sheet ? <AccountSheet onClose={() => setSheet(false)} onApprove={(link) => { setSheet(false); setApprove(link); }} /> : null}
      {enterPairCode && !approve ? (
        <Modal className="ag-card ag-guest-dialog" aria-label={t("onboarding.linkADevice")} onClose={closeApprove}>
          <h2>{t("onboarding.linkADevice")}</h2>
          <PairCodeEntry onApprove={setApprove} />
          <button className="button outline" onClick={closeApprove}>{t("common.cancel")}</button>
        </Modal>
      ) : null}
      {approve ? <ApprovePairing link={approve} onDone={closeApprove} /> : null}
      {plusSignup.pending ? null : <SignupPhotos />}
      <UseHereDialog />
    </>
  );
}
