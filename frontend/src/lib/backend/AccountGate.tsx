import type { InkStroke } from "#lib/drawing";
/**
 * Sign-in, signup, device linking and the account sheet of the hidden real-backend test build.
 * Every step calls the shared core in the worker (`real.ts`); this file only owns forms,
 * presentation state and the browser APIs (WebAuthn, QR rendering, clipboard).
 */
import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import QRCode from "qrcode";
import Modal from "../Modal";
import { GuestAccount, type GuestAccountTab } from "./guest";
import { observable, useStore } from "../store";
import { ContactImportFlow } from "../pages/SignalImportPage";
import ProfilePhotosStep from "../components/ProfilePhotosStep";
import ProfileBackgroundsEditor from "../components/ProfileBackgroundsEditor";
import ProfileInterestsStep from "../components/ProfileInterestsStep";
import { privateNameProblem } from "../components/PrivateNameField";
import { backend } from ".";
import { useProfileImagePicker, type ProfileImageKind } from "../profile-images";
import type { CropPoint } from "../profile-crop";
import { notify } from "../demo";
import { adoptStatus, answerUseHere, claimDevice, core, deviceLock, enrollPasskey, parsePairLink, passkeyLogin, refreshConnections, refreshFeed, session, signOut, syncNow, useHere } from "./real";
import type { CoreConnection, CorePerson, CoreStatus } from "./types";
import { localProfile, normalizeUsername, setLocalUsername, usernameProblem } from "../local-profile";
import { nextSignupStep, signupProgress, type ProfileStepId } from "../signup-steps";
import { accountSheet } from "./account-sheet";
import { ReauthDialog } from "../components/SecuritySettings";
import { ProtectAccountDialog, RecoveryKeySave } from "../components/AccountProtection";
import { isProtected } from "../protect-account";
import "./AccountGate.css";

/** The steps right after "Create account", in the order of lib/signup-steps.ts. */
const signupPhotos = observable({ step: null as ProfileStepId | null });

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
      <Field label="Username" autoComplete="username" autoCapitalize="none" spellCheck={false} required value={value}
        aria-invalid={!!problem || check?.available === false} aria-describedby="ag-username-status"
        onChange={(e) => onChange(normalizeUsername(e.target.value))} />
      <p id="ag-username-status" className={problem || check?.available === false ? "ag-error" : "ag-note"} aria-live="polite">
        {problem ? problem : !check ? "" : check.available ? `${value} is available.` : `${value} is already taken.`}
      </p>
      {check && !check.available && check.suggestions.length ? (
        <div className="ag-suggestions" role="group" aria-label="Available usernames">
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

/** Core error codes → short sentences; unknown codes are shown as they are. */
function message(error: unknown) {
  const raw = error instanceof Error ? error.message : String(error);
  const known: Record<string, string> = {
    "invalid_verification": "That code isn’t right or has expired. Check the email and try again.",
    wrong_password: "That password isn’t right. Try again (no new code needed).",
    too_many_attempts: "Too many attempts. Wait a little, then try again.",
    passkey_unavailable: "No ready passkey was found for this email. Check the address or sign in another way and add a passkey.",
    passkey_cancelled: "The passkey prompt was closed.",
    passkey_prf_unavailable: "This passkey can’t unlock your account here (no PRF support).",
    passkey_setup_incomplete: "This passkey was never fully set up, so it can’t unlock your account. Log in with an email code, then add a passkey in Settings → Account.",
    passkey_unknown: "This passkey isn’t linked to an account any more. Log in with an email code, then add a new passkey in Settings → Account.",
    passkey_verification_failed: "The passkey couldn’t be verified. Try again, or log in with an email code.",
    password_too_short: "Choose a password with at least 12 characters.",
    password_too_long: "That password is too long.",
    invalid_migration_code: "That code is wrong or expired. Check your code and try again.",
    invalid_credentials: "Wrong email or password.",
    invalid_authenticator_code: "That code is wrong. Enter the current code from your authenticator app.",
    login_expired: "This login has expired. Start over.",
    no_recovery_key: "That didn’t work. Check the code and your recovery key.",
    account_not_found: "That didn’t work. Check the code and your recovery key.",
    invalid_recovery_key: "That recovery key isn’t right. Check it and try again.",
    wrong_recovery_key: "That recovery key isn’t right. Check it and try again.",
    email_already_registered: "An account already uses this email. Log in instead.",
    guest_data_requires_signup: "Sign up in this browser to keep your guest contacts and chats. To log in to a different account, use another browser profile.",
    username_taken: "That username is already taken. Pick another one.",
    invalid_username: "Use 3–40 lowercase letters, numbers or _, starting with a letter.",
    signup_full: "The beta is full for now. Thank you for your interest! Please try again later.",
    signup_email_not_allowed: "This email address hasn’t been approved for the preview.",
    signup_email_domain_not_allowed: "Use an email address approved for this preview.",
    transport_failed: "The server can’t be reached.",
    locked_elsewhere: "SocialHub is open in another tab or window.",
  };
  for (const [code, text] of Object.entries(known)) if (raw.includes(code)) return text;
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
    if (!emailLooksValid(email)) return setError("Enter a valid email address.");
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
    <form className="ag-form" onSubmit={submit} aria-label="Log in">
      <p className="ag-note">{step === "email_code"
        ? migration
          ? `If this older account uses email codes, we sent one to ${email.trim()}.`
          : `We sent a 6-digit code to ${email.trim()}. It expires in 10 minutes.`
        : "Enter the 6-digit code from your authenticator app."}</p>
      <Field label={step === "email_code" ? "Code from the email" : "Authenticator code"} inputMode="numeric" autoComplete="one-time-code"
        maxLength={6} required autoFocus value={code} onChange={(e) => setCode(e.target.value.replace(/[^0-9]/g, ""))} />
      <button className="button primary" disabled={busy || code.length !== 6}>Log in</button>
      {step === "email_code" ? <button type="button" className="button outline" disabled={busy}
        onClick={() => void run(async () => { await core("password_login_resend"); notify(migration ? "Check your email for a new code." : "We sent a new code."); })}>Send a new code</button> : null}
      <button type="button" className="ag-link" onClick={() => { setStep(null); setMigration(false); setCode(""); setError(""); }}>Start over</button>
      {step === "authenticator" ? <button type="button" className="ag-link" onClick={() => setRecovering(true)}>Lost your authenticator? Use your recovery key</button> : null}
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </form>
  );
  if (migration) return (
    <div className="ag-form" aria-label="Sign in with an older account">
      <p className="ag-note">For an older account, verify with the code you normally use. You’ll only need this once.</p>
      <button type="button" className="button outline" disabled={busy} onClick={() => migrate("email")}>Email me a code</button>
      <button type="button" className="button outline" disabled={busy} onClick={() => migrate("authenticator")}>Use an authenticator code</button>
      <button type="button" className="ag-link" onClick={() => { setMigration(false); setError(""); }}>Back to log in</button>
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </div>
  );
  return (
    <form className="ag-form" onSubmit={submit} aria-label="Log in" noValidate>
      <button type="button" className="button primary" disabled={busy} onClick={() => void run(() => passkeyLogin())}>
        Log in with a passkey
      </button>
      <p className="ag-or" aria-hidden="true"><span>or</span></p>
      <Field label="Email" type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
      <Field label="Password" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
      <button className="button outline" disabled={busy || !email.trim() || !password}>{busy ? "Logging in…" : "Log in with password"}</button>
      <button type="button" className="ag-link" onClick={() => setRecovering(true)}>Forgot your password?</button>
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
      {error === "Wrong email or password." ? (
        <button type="button" className="ag-link" onClick={() => { setMigration(true); setError(""); }}>Sign in with an older account</button>
      ) : null}
    </form>
  );
}

/**
 * Forgotten password with the recovery key: email → code → key + new password. The code is
 * only sent when the address has a recovery key; the screen reads the same either way.
 */
export function Recover({ initialEmail, onBack }: { initialEmail: string; onBack: () => void }) {
  const { busy, error, run, setError } = useBusy();
  const [email, setEmail] = useState(initialEmail);
  const [verification, setVerification] = useState("");
  const [code, setCode] = useState("");
  const [key, setKey] = useState("");
  const [password, setPassword] = useState("");
  const [repeat, setRepeat] = useState("");
  const [newKey, setNewKey] = useState<{ key: string; status: CoreStatus } | null>(null);
  if (newKey) return (
    <div className="ag-form" aria-label="Your new recovery key">
      <p className="ag-note">You’re back in. Your old recovery key no longer works. Save the new one now.</p>
      <RecoveryKeySave keyText={newKey.key} email={email.trim()} onDone={() => adoptStatus(newKey.status)} />
    </div>
  );
  function submit(event: FormEvent) {
    event.preventDefault();
    if (!verification) {
      if (!emailLooksValid(email)) return setError("Enter a valid email address.");
      void run(async () => setVerification((await core<{ verification_id: string }>("recover_email_code", { email: email.trim() })).verification_id));
      return;
    }
    if (password.length < 12) return setError("Choose a password with at least 12 characters.");
    if (password !== repeat) return setError("The passwords don’t match.");
    void run(async () => {
      const result = await core<CoreStatus & { recovery_key: string }>("recover", {
        email: email.trim(), verification_id: verification, code: code.trim(), recovery_key: key, password,
      });
      setNewKey({ key: result.recovery_key, status: result });
    });
  }
  return (
    <form className="ag-form" onSubmit={submit} aria-label="Recover your account" noValidate>
      <p className="ag-note">{verification
        ? `If ${email.trim()} has an account with a recovery key, we sent it a 6-digit code.`
        : "Use the recovery key you saved to get back in and choose a new password."}</p>
      <Field label="Email" type="email" autoComplete="username" required disabled={!!verification} value={email} onChange={(e) => setEmail(e.target.value)} />
      {verification ? <>
        <Field label="Code from the email" inputMode="numeric" autoComplete="one-time-code" maxLength={6} required value={code}
          onChange={(e) => setCode(e.target.value.replace(/[^0-9]/g, ""))} />
        <Field label="Recovery key" autoComplete="off" autoCapitalize="characters" spellCheck={false} required value={key} onChange={(e) => setKey(e.target.value)} />
        <Field label="New password" type="password" autoComplete="new-password" minLength={12} required value={password} onChange={(e) => setPassword(e.target.value)} />
        <Field label="Repeat new password" type="password" autoComplete="new-password" required value={repeat} onChange={(e) => setRepeat(e.target.value)} />
        <button className="button primary" disabled={busy || code.length !== 6 || !key.trim() || !password}>Recover account</button>
      </> : <button className="button primary" disabled={busy || !email.trim()}>Send code</button>}
      <button type="button" className="ag-link" onClick={onBack}>Back to log in</button>
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </form>
  );
}

function SignUp() {
  const { busy, error, run, setError } = useBusy();
  const [email, setEmail] = useState("");
  const [verification, setVerification] = useState("");
  const [code, setCode] = useState("");
  const [username, setUsername] = useState(localProfile.username);
  const [password, setPassword] = useState("");
  const check = useUsernameCheck(verification ? username : "");
  function submit(e: FormEvent) {
    e.preventDefault();
    if (busy) return;
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())) {
      setError("Enter a valid email address.");
      return;
    }
    if (verification) {
      const problem = !/^\d{6}$/.test(code.trim()) ? "Enter the 6-digit code from your email."
        : usernameProblem(username) || (check?.available === false ? "Choose an available username." : "")
        || (password.length < 12 ? "Choose a password with at least 12 characters." : "");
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
      if (session.phase === "guest") {
        const prepared = await core<CoreStatus>("signup_prepare", { password });
        if (!prepared.anonymous) {
          adoptStatus(prepared);
          return;
        }
      }
      const status = await core<CoreStatus>("signup", { email: email.trim(), username, password, verification_id: verification, code: code.trim() });
      if (!status.anonymous) signupPhotos.step = nextSignupStep("account");
      adoptStatus(status);
      setLocalUsername(username);
    });
  }
  return (
    <form className="ag-form" onSubmit={submit} aria-label="Sign up" noValidate>
      <Field label="Email" type="email" autoComplete="email" required readOnly={!!verification} value={email} onChange={(e) => setEmail(e.target.value)} />
      {verification ? (
        <>
          <p className="ag-note">We sent a 6-digit code to {email}.</p>
          <Field label="Code from the email" inputMode="numeric" autoComplete="one-time-code" required value={code} onChange={(e) => setCode(e.target.value)} />
          <p className="ag-note">Choose a public username and password to finish creating your account.</p>
          <UsernameField value={username} onChange={setUsername} check={check} />
          <Field label="Password" type="password" autoComplete="new-password" minLength={12} required value={password} onChange={(e) => setPassword(e.target.value)} />
        </>
      ) : null}
      {verification ? <button type="button" className="button outline" disabled={busy}
        onClick={() => { setVerification(""); setCode(""); setError(""); }}>Change email or request a new code</button> : null}
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
      <button className="button primary" disabled={busy}>{verification ? "Create account" : "Send code"}</button>
    </form>
  );
}

/**
 * One signup step, wired to the core: the private name (required, saved end-to-end encrypted in
 * the private profile) with the optional private photo, then the optional public photo (each
 * photo is checked once, then saved).
 */
function SignupPhotoStep({ kind, onNext }: { kind: ProfileImageKind; onNext: () => void }) {
  const picker = useProfileImagePicker(kind);
  // The private name entered as a guest is kept (it is already in the private profile), editable.
  const [name, setName] = useState(localProfile.name);
  const [nameError, setNameError] = useState("");
  const [saving, setSaving] = useState(false);
  const pickerProps = { state: picker.state, step: signupProgress(kind), onChoose: (file: File) => void picker.choose(file),
    onSave: (point?: CropPoint, strokes?: InkStroke[]) => void picker.save(point, strokes), onRemove: () => void picker.remove(), onCancel: picker.reset };
  if (kind === "public") return <ProfilePhotosStep kind="public" {...pickerProps} onSkip={onNext} onContinue={onNext} />;
  async function saveName() {
    const problem = privateNameProblem(name, true);
    if (problem) return setNameError(problem);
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
    <ProfilePhotosStep kind="private" {...pickerProps} name={name} nameError={nameError} saving={saving}
      onNameChange={(value) => { setName(value); setNameError(""); }} onContinue={() => void saveName()} />
  );
}
/** The optional backgrounds step (private and public), after the profile pictures. */
function SignupBackgroundStep({ onNext }: { onNext: () => void }) {
  useStore();
  const progress = signupProgress("background");
  const any = !!backend().profileBackgrounds?.current("private") || !!backend().profileBackgrounds?.current("public");
  return (
    <div className="profile-photos-step" data-component="ProfilePhotosStep">
      <p className="pps-progress" data-component="ProfilePhotosStep">Step {progress.index} of {progress.total} · optional</p>
      <h2 id="profile-photos-title" data-component="ProfilePhotosStep">Add a background</h2>
      <p className="pps-lead" data-component="ProfilePhotosStep">A picture behind your profile header and your card in People. No face needed.</p>
      <ProfileBackgroundsEditor />
      <p className="pps-later" data-component="ProfilePhotosStep">You can change, reposition or remove them any time.</p>
      <div className="pps-actions" data-component="ProfilePhotosStep">
        <button type="button" className={any ? "button primary" : "button outline"} onClick={onNext} data-component="ProfilePhotosStep">{any ? "Continue" : "Skip for now"}</button>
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
    <Modal className="ag-card ag-guest-dialog ag-photos-dialog" aria-labelledby={step === "interests" ? "profile-interests-title" : "profile-photos-title"} onClose={() => (signupPhotos.step = null)}>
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
        <p className="ag-note">Already signed in on another device? Link this one without typing your account password.</p>
        {error ? <p className="ag-error" role="alert">{error}</p> : null}
        <button className="button primary" disabled={busy} onClick={start}>Show link</button>
      </div>
    );
  if (!approved)
    return (
      <div className="ag-form ag-pair">
        <img src={qr} alt="QR code to link this device" width={240} height={240} />
        <p className="ag-note">Scan this on a signed-in device, or open the link there. Then check both show the same code.</p>
        <code className="ag-code" aria-label="Match code">{pair.code}</code>
        <input readOnly aria-label="Link for the other device" value={pair.url} onFocus={(e) => e.currentTarget.select()} />
        <p className="ag-note" aria-live="polite">Waiting for approval…</p>
      </div>
    );
  return (
    <form className="ag-form" onSubmit={finish} aria-label="Finish linking">
      <p className="ag-note">Approved. Choose a password for this device.</p>
      <Field label="Device password" type="password" autoComplete="new-password" minLength={12} required value={password} onChange={(e) => setPassword(e.target.value)} />
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
      <button className="button primary" disabled={busy}>Finish linking</button>
    </form>
  );
}

function SignedOut({ initialTab, onClose }: { initialTab: GuestAccountTab; onClose: () => void }) {
  const [tab, setTab] = useState(initialTab);
  const tabs = [
    ["signup", "Sign up"],
    ["login", "Log in"],
    ["link", "Link device"],
  ] as const;
  const title = tabs.find(([id]) => id === tab)?.[1];
  return (
    <Modal className="ag-card ag-guest-dialog" aria-label="SocialHub account" onClose={onClose}>
      <div className="ag-guest-heading">
        <h2>{title}</h2>
        <button className="ag-guest-close" type="button" aria-label="Close" onClick={onClose}>
          <svg width="18" height="18" viewBox="0 0 20 20" fill="none" aria-hidden="true">
            <path d="m5 5 10 10M15 5 5 15" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
          </svg>
        </button>
      </div>
      <div className="ag-tabs" role="tablist" aria-label="Account options">
        {tabs.map(([id, label]) => (
          <button key={id} type="button" role="tab" aria-label={id === "link" ? "Link this device" : undefined} aria-selected={tab === id} onClick={() => setTab(id)}>
            {label}
          </button>
        ))}
      </div>
      {session.phase === "starting" ? <p role="status">Opening SocialHub…</p>
        : session.phase === "failed" ? <p className="ag-error" role="alert">{session.error}</p>
        : tab === "login" ? <LogIn /> : tab === "signup" ? <SignUp /> : <LinkDevice />}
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
      <Field label="Pairing code or device link" value={value} onChange={(event) => setValue(event.target.value)} />
      {error ? <p className="ag-error" role="alert">Couldn’t find that pairing. Check the code or get a new one on the other device.</p> : null}
      <button className="button outline" disabled={busy || !value.trim()}>Review device</button>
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
        <h2 id="ag-approve-title">Link a new device?</h2>
        <p className="ag-note">Only approve if the other screen shows this code:</p>
        <code className="ag-code" aria-label="Match code">{code}</code>
        {error ? <p className="ag-error" role="alert">{error}</p> : null}
        <div className="ag-row">
          <button className="button outline" onClick={onDone}>Cancel</button>
          <button
            className="button primary"
            disabled={busy || !code}
            onClick={() => void run(async () => {
              await core("pairing_approve", link);
              notify("Device approved. Finish on the new device.");
              onDone();
            })}
          >
            Approve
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
      <summary>Connections and sharing</summary>
      <form className="ag-form" onSubmit={(e) => {
        e.preventDefault();
        void run(async () => {
          const { people } = await core<{ people: CorePerson[] }>("people", { query: query.trim() });
          setFound(people.filter((person) => person.id !== session.status?.account?.id));
        });
      }}>
        <Field label="Find by username" value={query} onChange={(e) => setQuery(e.target.value)} maxLength={40} />
        <button className="button outline" disabled={busy || !query.trim()}>Find people</button>
      </form>
      {found.filter(({ id }) => !connections.some(({ peer }) => peer.id === id)).map(({ id, username }) => (
        <button key={id} className="button outline" disabled={busy} onClick={() => void run(async () => {
          await core("connection_request", { id });
          setFound((people) => people.filter((person) => person.id !== id));
          notify(`Connection request sent to ${username}.`);
        })}>Connect with {username}</button>
      ))}
      {requests.map(({ id, sender }) => (
        <button key={id} className="button outline" disabled={busy} onClick={() => void run(async () => {
          await core("connection_accept", { id });
          await refresh();
        })}>Accept {sender.username}</button>
      ))}
      {connections.map(({ peer, close }) => (
        <button key={peer.id} className="button outline" disabled={busy} onClick={() => void run(async () => {
          await core("connection_close", { id: peer.id, close: !close });
          await refresh();
        })}>{close ? `Remove ${peer.username} from close friends` : `Add ${peer.username} to close friends`}</button>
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
          Share past met posts with future connections
        </label>
      ) : null}
      {error ? <p className="ag-error" role="alert">{error}</p> : null}
    </details>
  );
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
    notify("Passkey added. You can log in with it now.");
  }
  return (
    <div className="ag-dialog" role="dialog" aria-modal="true" aria-labelledby="ag-account-title" onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div className="ag-card">
        <h2 id="ag-account-title">Account</h2>
        <dl className="ag-facts">
          <dt>Signed in as</dt>
          <dd>{status?.account?.username} · {status?.email}</dd>
          <dt>Contacts</dt>
          <dd aria-label="Sync status">{session.pending ? `${session.pending} waiting to sync` : "All synced"}{session.lastSync ? ` · checked ${new Date(session.lastSync).toLocaleTimeString()}` : ""}</dd>
          {session.timings ? (
            <>
              <dt>Core load</dt>
              <dd>WASM {session.timings.wasm_ms} ms · journal {session.timings.restore_ms} ms</dd>
            </>
          ) : null}
        </dl>
        <button className="button outline" disabled={busy} onClick={() => void run(async () => { await syncNow(); await refreshConnections(); await refreshFeed(); })}>Sync now</button>
        <button className="button outline" disabled={busy} onClick={() => void run(addPasskey)}>Add a passkey</button>
        {confirming && backend().security ? <ReauthDialog security={backend().security!} onClose={() => setConfirming(false)}
          onDone={() => { setConfirming(false); void run(addPasskey); }} /> : null}
        <ConnectionsSettings />
        {protectFirst && backend().security ? <ProtectAccountDialog security={backend().security!} email={status?.email ?? ""}
          onClose={() => setProtectFirst(false)} onProtected={() => setProtectFirst(false)}
          signOut={() => { setProtectFirst(false); void run(leave); }} /> : null}
        <PairCodeEntry onApprove={onApprove} />
        {error ? <p className="ag-error" role="alert">{error}</p> : null}
        <div className="ag-row">
          <button className="button outline" onClick={onClose}>Close</button>
          <button className="button primary" disabled={busy} onClick={() => void run(async () => {
            const security = backend().security;
            const protection = security?.mode() === "account" ? await security.protection().catch(() => null) : null;
            if (protection && !isProtected(protection)) return setProtectFirst(true);
            await leave();
          })}>Sign out</button>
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
      <h2 id="ag-use-here-title">SocialHub is open in another tab or window</h2>
      <p className="ag-note">Use it here instead? The other tab saves its changes and pauses.</p>
      <div className="ag-row">
        <button type="button" className="button outline" onClick={() => answerUseHere(false)}>Not now</button>
        <button type="button" className="button primary" onClick={() => answerUseHere(true)}>Use here</button>
      </div>
    </Modal>
  );
}

/** This tab handed the device to another one: nothing else is shown until "Use here". */
function OpenElsewhere() {
  return (
    <main className="ag-screen ag-open-elsewhere">
      <section className="ag-card" aria-labelledby="ag-elsewhere-title">
        <h1 id="ag-elsewhere-title">SocialHub is open in another tab</h1>
        <p className="ag-note">Your account can be open in one tab or window at a time, so its encrypted data stays consistent.</p>
        <button type="button" className="button primary" disabled={deviceLock.busy} onClick={() => void useHere()}>
          {deviceLock.busy ? "Opening…" : "Use here"}
        </button>
      </section>
    </main>
  );
}

export default function AccountGate({ children }: { children: ReactNode }) {
  useStore();
  const sheet = accountSheet.open;
  const setSheet = (open: boolean) => { accountSheet.open = open; };
  const [guestTab, setGuestTab] = useState<GuestAccountTab | null>(null);
  const phase = session.phase;
  useEffect(() => {
    if (phase === "signed_in") setGuestTab(null);
    else signupPhotos.step = null;
  }, [phase]);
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
  if (session.phase !== "signed_in")
    return (
      <GuestAccount.Provider value={setGuestTab}>
        {children}
        <UseHereDialog />
        {guestTab || approve || enterPairCode ? (
          <SignedOut key={guestTab ?? "login"} initialTab={guestTab ?? "login"} onClose={() => {
            setGuestTab(null);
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
        <Modal className="ag-card ag-guest-dialog" aria-label="Link a device" onClose={closeApprove}>
          <h2>Link a device</h2>
          <PairCodeEntry onApprove={setApprove} />
          <button className="button outline" onClick={closeApprove}>Cancel</button>
        </Modal>
      ) : null}
      {approve ? <ApprovePairing link={approve} onDone={closeApprove} /> : null}
      <SignupPhotos />
      <UseHereDialog />
    </>
  );
}
