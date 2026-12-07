/**
 * Settings → Security (docs/specs/account-security.md): signed-in devices with sign-out, password
 * and passkeys, the recovery key, the security-alert note and the app lock. Credential changes
 * ask "Confirm it’s you" when the server wants a recent re-authentication, then run again.
 * Apple counterpart: apple/SocialHub/Sources/Features/Security/SecuritySettingsView.swift and
 * SecuritySheets.swift (copy in SecurityCopy, apple/SocialHubKit/Sources/SocialHubKit/LiveSecurity.swift).
 */
import { useEffect, useState, type FormEvent } from "react";
import Modal from "#lib/Modal";
import { notify } from "#lib/demo";
import { useStore } from "#lib/store";
import type { AccountProtection, ReauthOptions, ReauthProof, SecurityBackend, SecurityDevice } from "#lib/backend/types";
import { PROTECTION_COPY, ProtectionSummary, RecoveryKeySave, SecondFactorChoice } from "./AccountProtection";
import { appLock, disableAppLock, enableAppLock, LOCK_AFTER, setLockAfter, DEFAULT_LOCK_AFTER } from "#lib/app-lock";
import "./PrivacyDialogs.css";
import "./SecuritySettings.css";

export const COPY = {
  devicesTitle: "Devices",
  devicesNote: "Devices signed in to your account. Sign out any you don’t recognise.",
  thisDevice: "This device",
  signOut: "Sign out",
  signOutOthers: "Sign out of all other devices",
  signOutOthersQuestion: "Sign out of all other devices?",
  signOutExplain: "It loses access at once, and its data is cleared the next time it connects. To use it again, sign in with an email code, a passkey or a device link.",
  signOutSmallPrint: "Signing out can’t take back data a device already downloaded.",
  passwordTitle: "Password and passkeys",
  changePassword: "Change password",
  newPassword: "New password",
  repeatPassword: "Repeat new password",
  passwordChanged: "Password changed.",
  passwordTooShort: "Choose a password with at least 12 characters.",
  passwordsDiffer: "The passwords don’t match.",
  addPasskey: "Add a passkey",
  recoveryTitle: "Recovery key",
  recoveryHave: "You have a recovery key.",
  recoveryNone: "No recovery key yet. It lets you back in if you forget your password.",
  recoveryCreate: "Create a recovery key",
  recoveryReplace: "Replace recovery key",
  recoveryRemove: "Remove recovery key",
  recoveryRemoved: "Recovery key removed.",
  recoveryNewTitle: "Your new recovery key",
  recoveryNewNote: "Store it offline. It is shown once. Anyone with it and your email address can unlock your account.",
  alertsTitle: "Security alerts",
  alertsNote: "We email you and send a notification when a new device signs in, when your password, passkeys or recovery key change, and when your recovery key is used. These alerts can’t be turned off.",
  appLockTitle: "App lock",
  appLockSwitch: "Lock SocialHub",
  appLockAfter: "Lock after",
  appLockWebNote: "Unlock with a PIN of 6 to 12 digits. The lock hides SocialHub in this browser after the chosen time. It adds no encryption: someone with this browser’s developer tools can get past it.",
  guestNote: "Devices, password and recovery key are for accounts.",
  reauthTitle: "Confirm it’s you",
  reauthNote: "For your security, confirm it’s you before you change this.",
  signedOut: "Signed out.",
} as const;

/** "today", "yesterday", "6 Dec" (with the year when it isn't this year); same as the Apple app. */
export function securityDay(iso: string, now = new Date()): string {
  const date = new Date(iso);
  const start = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const days = Math.round((start(now) - start(date)) / 86_400_000);
  if (days === 0) return "today";
  if (days === 1) return "yesterday";
  const format: Intl.DateTimeFormatOptions = date.getFullYear() === now.getFullYear()
    ? { day: "numeric", month: "short" }
    : { day: "numeric", month: "short", year: "numeric" };
  return date.toLocaleDateString("en-GB", format);
}
export function deviceLine(device: SecurityDevice, now = new Date()) {
  return `Signed in ${securityDay(device.created_at, now)} · Active ${securityDay(device.last_seen_at, now)}`;
}

export function securityError(error: unknown): string {
  const text = String((error as Error)?.message ?? error);
  if (text.includes("invalid_verification")) return "That code is wrong or expired. Request a new one.";
  if (text.includes("invalid_authenticator_code")) return "That authenticator code is wrong. Try the next one.";
  if (text.includes("passkey_cancelled")) return "Passkey check cancelled.";
  if (text.includes("too_many_attempts")) return "Too many attempts. Please wait and try again.";
  if (text.includes("reauthentication_required")) return "Confirm it’s you first.";
  if (text.includes("password_too_short")) return COPY.passwordTooShort;
  if (text.includes("current_device")) return "Use Log out for this device.";
  if (text.includes("invalid_pin")) return "Choose a PIN of 6 to 12 digits.";
  return "Something went wrong. Please try again.";
}
const needsReauth = (error: unknown) => String((error as Error)?.message ?? error).includes("reauthentication_required");

/** "Confirm it’s you": passkey, authenticator app or an emailed code. */
export function ReauthDialog({ security, onDone, onClose }: { security: SecurityBackend; onDone: () => void; onClose: () => void }) {
  const [options, setOptions] = useState<ReauthOptions | null>(null);
  const [method, setMethod] = useState<"passkey" | "authenticator" | "email">("email");
  const [code, setCode] = useState("");
  const [verification, setVerification] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => {
    security.reauthOptions().then((next) => {
      setOptions(next);
      setMethod(next.methods[0] ?? "email");
    }, (failure) => setError(securityError(failure)));
  }, [security]);
  async function sendCode() {
    setError("");
    try {
      setVerification((await security.sendReauthCode()).verification_id);
    } catch (failure) {
      setError(securityError(failure));
    }
  }
  async function confirm(event: FormEvent) {
    event.preventDefault();
    let proof: ReauthProof;
    if (method === "passkey") proof = { method: "passkey" };
    else if (method === "authenticator") proof = { method: "authenticator", code: code.trim() };
    else if (!verification) return setError("Send the code first.");
    else proof = { method: "email", verification_id: verification, code: code.trim() };
    setBusy(true);
    setError("");
    try {
      await security.reauth(proof);
      onDone();
    } catch (failure) {
      setError(securityError(failure));
      setBusy(false);
    }
  }
  return (
    <Modal className="privacy-dialog" aria-label={COPY.reauthTitle} onClose={busy ? undefined : onClose} data-component="ReauthDialog">
      <h2>{COPY.reauthTitle}</h2>
      <form onSubmit={confirm} noValidate aria-busy={busy}>
        <p>{COPY.reauthNote}</p>
        {options && options.methods.length > 1 ? (
          <div className="privacy-methods" role="radiogroup" aria-label="How to confirm">
            {options.methods.map((m) => (
              <label key={m}><input type="radio" name="security-reauth" checked={method === m} onChange={() => { setMethod(m); setCode(""); setError(""); }} />
                {m === "passkey" ? "Passkey" : m === "authenticator" ? "Authenticator app" : "Code by email"}</label>
            ))}
          </div>
        ) : null}
        {method === "passkey" ? <p className="privacy-small">Your browser asks for your passkey.</p> : <>
          {method === "email" ? <button type="button" className="button outline" disabled={!options} onClick={() => void sendCode()}>
            {verification ? "Send a new code" : `Send a code to ${options?.email ?? "your email"}`}</button> : null}
          <label className="privacy-field">
            <span>{method === "email" ? "Code from the email" : "Code from your authenticator app"}</span>
            <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.currentTarget.value.replace(/\D/g, ""))} />
          </label>
        </>}
        {error ? <p className="privacy-error" role="alert">{error}</p> : null}
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="submit" className="button primary" disabled={busy || !options || (method !== "passkey" && code.length !== 6)}>{busy ? "Confirming…" : "Confirm"}</button>
        </div>
      </form>
    </Modal>
  );
}

type Dialog =
  | { kind: "sign-out"; device: SecurityDevice }
  | { kind: "sign-out-others" }
  | { kind: "password" }
  | { kind: "recovery-key"; key: string }
  | null;

export interface SecuritySettingsProps {
  security?: SecurityBackend;
}

export default function SecuritySettings({ security }: SecuritySettingsProps) {
  const mode = security?.mode() ?? "guest";
  const account = mode !== "guest" && !!security;
  const [devices, setDevices] = useState<SecurityDevice[] | null>(null);
  const [recovery, setRecovery] = useState<boolean | null>(null);
  const [protection, setProtection] = useState<AccountProtection | null>(null);
  const [dialog, setDialog] = useState<Dialog>(null);
  /** The change waiting for "Confirm it’s you". */
  const [pending, setPending] = useState<null | (() => Promise<void>)>(null);
  const [status, setStatus] = useState("");
  const [busy, setBusy] = useState(false);

  async function refresh() {
    if (!account) return;
    try {
      const [list, hasKey, state] = await Promise.all([security!.devices(), security!.recoveryKey(), security!.protection()]);
      setDevices(list);
      setRecovery(hasKey);
      setProtection(state);
    } catch (failure) {
      setStatus(securityError(failure));
    }
  }
  useEffect(() => { void refresh(); }, [account]);

  /** Run a change; when the server wants a recent re-authentication, ask first and run it again. */
  async function guarded(change: () => Promise<void>) {
    setStatus("");
    setBusy(true);
    try {
      await change();
    } catch (failure) {
      if (needsReauth(failure)) setPending(() => change);
      else setStatus(securityError(failure));
    } finally {
      setBusy(false);
    }
  }

  const others = devices?.filter((device) => !device.current) ?? [];
  return (
    <div className="security-settings" data-component="SecuritySettings">
      {account ? <>
        <section aria-labelledby="security-protection-title">
          <h3 id="security-protection-title">{PROTECTION_COPY.title}</h3>
          <ProtectionSummary protection={protection} />
        </section>
        <section aria-labelledby="security-devices-title">
          <h3 id="security-devices-title">{COPY.devicesTitle}</h3>
          <p className="note">{COPY.devicesNote}</p>
          <ul className="security-devices" aria-label="Signed-in devices">
            {(devices ?? []).map((device) => (
              <li key={device.id} data-security-device={device.id}>
                <div>
                  <span className="name">{device.label}</span>
                  {device.current && device.label !== COPY.thisDevice ? <span className="this-device">{COPY.thisDevice}</span> : null}
                  <span className="meta">{deviceLine(device)}</span>
                </div>
                {device.current ? null : (
                  <button type="button" className="button outline" aria-label={`${COPY.signOut} ${device.label}`} disabled={busy}
                    onClick={() => setDialog({ kind: "sign-out", device })}>{COPY.signOut}</button>
                )}
              </li>
            ))}
          </ul>
          {others.length ? (
            <button type="button" className="button outline wide" disabled={busy} onClick={() => setDialog({ kind: "sign-out-others" })}>{COPY.signOutOthers}</button>
          ) : null}
          <p className="note">{COPY.signOutSmallPrint}</p>
        </section>
        <section aria-labelledby="security-password-title">
          <h3 id="security-password-title">{COPY.passwordTitle}</h3>
          <div className="security-actions">
            <button type="button" className="button outline" disabled={busy} onClick={() => setDialog({ kind: "password" })}>{COPY.changePassword}</button>
            <button type="button" className="button outline" disabled={busy} onClick={() => void guarded(async () => {
              await security!.addPasskey();
              notify("Passkey added. You can log in with it now.");
              await refresh();
            })}>{COPY.addPasskey}</button>
          </div>
        </section>
        <SecondFactorChoice security={security!} protection={protection} run={guarded} onChanged={refresh} />
        <section aria-labelledby="security-recovery-title">
          <h3 id="security-recovery-title">{COPY.recoveryTitle}</h3>
          <p className="note" data-recovery-state={recovery === null ? undefined : recovery ? "on" : "off"}>{recovery ? COPY.recoveryHave : COPY.recoveryNone}</p>
          <div className="security-actions">
            <button type="button" className="button outline" disabled={busy || recovery === null} onClick={() => void guarded(async () => {
              const key = await security!.createRecoveryKey();
              setRecovery(true);
              setDialog({ kind: "recovery-key", key });
            })}>{recovery ? COPY.recoveryReplace : COPY.recoveryCreate}</button>
            {recovery ? <button type="button" className="button outline" disabled={busy} onClick={() => void guarded(async () => {
              await security!.removeRecoveryKey();
              setRecovery(false);
              await refresh();
              notify(COPY.recoveryRemoved);
            })}>{COPY.recoveryRemove}</button> : null}
          </div>
        </section>
        <section aria-labelledby="security-alerts-title">
          <h3 id="security-alerts-title">{COPY.alertsTitle}</h3>
          <p className="note">{COPY.alertsNote}</p>
        </section>
      </> : <p className="note" data-security-guest>{COPY.guestNote}</p>}
      <AppLockSettings />
      <p className="status" role="status">{status}</p>

      {dialog?.kind === "sign-out" || dialog?.kind === "sign-out-others" ? (
        <Modal className="privacy-dialog" aria-label={dialog.kind === "sign-out" ? `Sign out ${dialog.device.label}?` : COPY.signOutOthersQuestion}
          onClose={() => setDialog(null)} data-component="SecuritySignOut">
          <h2>{dialog.kind === "sign-out" ? `Sign out ${dialog.device.label}?` : COPY.signOutOthersQuestion}</h2>
          <p>{COPY.signOutExplain}</p>
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={() => setDialog(null)}>Cancel</button>
            <button type="button" className="button danger" onClick={() => {
              const target = dialog;
              setDialog(null);
              void guarded(async () => {
                if (target.kind === "sign-out") await security!.signOut(target.device.id);
                else await security!.signOutOthers();
                notify(COPY.signedOut);
                await refresh();
              });
            }}>{COPY.signOut}</button>
          </div>
        </Modal>
      ) : null}
      {dialog?.kind === "password" ? (
        <PasswordDialog onClose={() => setDialog(null)} onSave={(password) => {
          setDialog(null);
          void guarded(async () => {
            await security!.changePassword(password);
            notify(COPY.passwordChanged);
          });
        }} />
      ) : null}
      {dialog?.kind === "recovery-key" ? (
        <Modal className="privacy-dialog" aria-label={COPY.recoveryNewTitle} onClose={() => setDialog(null)} data-component="RecoveryKeyDialog">
          <h2>{COPY.recoveryNewTitle}</h2>
          <RecoveryKeySave keyText={dialog.key} email={protection?.email ?? ""} onDone={() => { setDialog(null); void refresh(); }} />
        </Modal>
      ) : null}
      {pending && security ? (
        <ReauthDialog security={security} onClose={() => setPending(null)} onDone={() => {
          const change = pending;
          setPending(null);
          void guarded(change);
        }} />
      ) : null}
    </div>
  );
}

function PasswordDialog({ onSave, onClose }: { onSave: (password: string) => void; onClose: () => void }) {
  const [password, setPassword] = useState("");
  const [repeat, setRepeat] = useState("");
  const [error, setError] = useState("");
  return (
    <Modal className="privacy-dialog" aria-label={COPY.changePassword} onClose={onClose} data-component="ChangePasswordDialog">
      <h2>{COPY.changePassword}</h2>
      <form noValidate onSubmit={(event) => {
        event.preventDefault();
        if (password.length < 12) return setError(COPY.passwordTooShort);
        if (password !== repeat) return setError(COPY.passwordsDiffer);
        onSave(password);
      }}>
        <label className="privacy-field"><span>{COPY.newPassword}</span>
          <input type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.currentTarget.value)} /></label>
        <label className="privacy-field"><span>{COPY.repeatPassword}</span>
          <input type="password" autoComplete="new-password" value={repeat} onChange={(e) => setRepeat(e.currentTarget.value)} /></label>
        {error ? <p className="privacy-error" role="alert">{error}</p> : null}
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose}>Cancel</button>
          <button type="submit" className="button primary">{COPY.changePassword}</button>
        </div>
      </form>
    </Modal>
  );
}

/** App lock (this browser only): a switch, "Lock after", and a PIN chosen when it is turned on. */
function AppLockSettings() {
  useStore();
  const lock = appLock.settings;
  const [choosing, setChoosing] = useState(false);
  const [pin, setPin] = useState("");
  const [repeat, setRepeat] = useState("");
  const [error, setError] = useState("");
  const [after, setAfter] = useState(lock.enabled ? lock.afterSeconds : DEFAULT_LOCK_AFTER);
  async function save(event: FormEvent) {
    event.preventDefault();
    if (!/^\d{6,12}$/.test(pin)) return setError("Choose a PIN of 6 to 12 digits.");
    if (pin !== repeat) return setError("The PINs don’t match.");
    try {
      await enableAppLock(pin, after);
      setChoosing(false);
      setPin("");
      setRepeat("");
      setError("");
    } catch (failure) {
      setError(securityError(failure));
    }
  }
  return (
    <section aria-labelledby="security-app-lock-title">
      <h3 id="security-app-lock-title">{COPY.appLockTitle}</h3>
      <label className="toggle-row">
        <input type="checkbox" role="switch" checked={lock.enabled || choosing} data-testid="app-lock-switch" onChange={(event) => {
          if (event.currentTarget.checked) setChoosing(true);
          else {
            setChoosing(false);
            disableAppLock();
          }
        }} />
        <span>{COPY.appLockSwitch}</span>
      </label>
      <label className="security-select">
        <span>{COPY.appLockAfter}</span>
        <select aria-label={COPY.appLockAfter} value={lock.enabled ? lock.afterSeconds : after} disabled={!lock.enabled && !choosing} onChange={(event) => {
          const seconds = Number(event.currentTarget.value);
          setAfter(seconds);
          if (lock.enabled) setLockAfter(seconds);
        }}>
          {LOCK_AFTER.map((option) => <option key={option.seconds} value={option.seconds}>{option.label}</option>)}
        </select>
      </label>
      {choosing && !lock.enabled ? (
        <form className="security-pin" onSubmit={(event) => void save(event)} noValidate aria-label="Choose a PIN">
          <label className="privacy-field"><span>PIN</span>
            <input type="password" inputMode="numeric" autoComplete="new-password" maxLength={12} value={pin} onChange={(e) => setPin(e.currentTarget.value.replace(/\D/g, ""))} /></label>
          <label className="privacy-field"><span>Repeat PIN</span>
            <input type="password" inputMode="numeric" autoComplete="new-password" maxLength={12} value={repeat} onChange={(e) => setRepeat(e.currentTarget.value.replace(/\D/g, ""))} /></label>
          {error ? <p className="privacy-error" role="alert">{error}</p> : null}
          <div className="security-actions">
            <button type="button" className="button outline" onClick={() => { setChoosing(false); setError(""); }}>Cancel</button>
            <button type="submit" className="button primary">Turn on</button>
          </div>
        </form>
      ) : null}
      <p className="note">{COPY.appLockWebNote}</p>
    </section>
  );
}
