/**
 * Settings → Security (docs/specs/account-security.md): signed-in devices with sign-out, password
 * and passkeys, the recovery key, the security-alert note and the app lock. Credential changes
 * ask "Confirm it’s you" when the server wants a recent re-authentication, then run again.
 * Apple counterpart: apple/SocialHub/Sources/Features/Security/SecuritySettingsView.swift and
 * SecuritySheets.swift (copy in SecurityCopy, apple/SocialHubKit/Sources/SocialHubKit/LiveSecurity.swift).
 */
import { useEffect, useState, type FormEvent } from "react";
import PasswordStrength, { passwordProblem } from "./PasswordStrength";
import Modal from "#lib/Modal";
import { Recover } from "#lib/backend/AccountGate";
import { notify } from "#lib/demo";
import { useStore } from "#lib/store";
import type { AccountProtection, ReauthOptions, ReauthProof, SecurityBackend, SecurityDevice, SecurityPasskey } from "#lib/backend/types";
import { PROTECTION_COPY, ProtectionSummary, RecoveryKeySave, SecondFactorChoice } from "./AccountProtection";
import { appLock, disableAppLock, enableAppLock, LOCK_AFTER, setLockAfter, DEFAULT_LOCK_AFTER } from "#lib/app-lock";
import { t } from "#lib/i18n";
import { formatDate, locale } from "#lib/i18n/format";
import "./PrivacyDialogs.css";
import "./SecuritySettings.css";

/** Settings → Security wording, read at render time in the UI language. */
export const COPY = {
  get devicesTitle() { return t("settings.securityDevicesTitle"); },
  get devicesNote() { return t("settings.securityDevicesNote"); },
  get thisDevice() { return t("settings.securityThisDevice"); },
  get signOut() { return t("settings.securitySignOut"); },
  get signOutOthers() { return t("settings.securitySignOutOthers"); },
  get signOutOthersQuestion() { return t("settings.securitySignOutOthersQuestion"); },
  get signOutExplain() { return t("settings.securitySignOutExplain"); },
  get signOutSmallPrint() { return t("settings.securitySignOutSmallPrint"); },
  get passwordTitle() { return t("settings.securityPasswordTitle"); },
  get changePassword() { return t("settings.securityChangePassword"); },
  get newPassword() { return t("settings.securityNewPassword"); },
  get repeatPassword() { return t("settings.securityRepeatPassword"); },
  get passwordChanged() { return t("settings.securityPasswordChanged"); },
  get passwordTooShort() { return t("settings.securityPasswordTooShort"); },
  get passwordsDiffer() { return t("settings.securityPasswordsDiffer"); },
  get addPasskey() { return t("settings.addPasskey"); },
  get recoveryTitle() { return t("settings.securityRecoveryTitle"); },
  get recoveryHave() { return t("settings.securityRecoveryHave"); },
  get recoveryNone() { return t("settings.securityRecoveryNone"); },
  get recoveryCreate() { return t("settings.securityRecoveryCreate"); },
  get recoveryReplace() { return t("settings.securityRecoveryReplace"); },
  get recoveryRemove() { return t("settings.securityRecoveryRemove"); },
  get recoveryRemoved() { return t("settings.securityRecoveryRemoved"); },
  get recoveryNewTitle() { return t("settings.securityRecoveryNewTitle"); },
  get recoveryNewNote() { return t("settings.securityRecoveryNewNote"); },
  get alertsTitle() { return t("settings.securityAlertsTitle"); },
  get alertsNote() { return t("settings.securityAlertsNote"); },
  get appLockTitle() { return t("settings.appLockTitle"); },
  get appLockSwitch() { return t("settings.appLockSwitch"); },
  get appLockAfter() { return t("settings.appLockAfter"); },
  get appLockWebNote() { return t("settings.appLockWebNote"); },
  get guestNote() { return t("settings.securityGuestNote"); },
  get reauthTitle() { return t("settings.reauthTitle"); },
  get reauthNote() { return t("settings.reauthNote"); },
  get signedOut() { return t("settings.securitySignedOut"); },
};

/** "today", "yesterday", "6 Dec" (with the year when it isn't this year); same as the Apple app. */
export function securityDay(iso: string, now = new Date()): string {
  const date = new Date(iso);
  const start = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const days = Math.round((start(now) - start(date)) / 86_400_000);
  if (days === 0) return t("settings.dayToday");
  if (days === 1) return t("settings.dayYesterday");
  const format: Intl.DateTimeFormatOptions = date.getFullYear() === now.getFullYear()
    ? { day: "numeric", month: "short" }
    : { day: "numeric", month: "short", year: "numeric" };
  // English keeps the day-first "6 Dec" the app has always shown (and the Apple app shows).
  return locale().startsWith("en") ? date.toLocaleDateString("en-GB", format) : formatDate(date, format); // i18n-ignore: date format
}
export function deviceLine(device: SecurityDevice, now = new Date()) {
  return [t("settings.deviceSignedIn", { day: securityDay(device.created_at, now) }), t("settings.deviceActive", { day: securityDay(device.last_seen_at, now) })].join(" · ");
}

export function securityError(error: unknown): string {
  const text = String((error as Error)?.message ?? error);
  if (text.includes("invalid_verification")) return t("settings.errorInvalidCode");
  if (text.includes("invalid_authenticator_code")) return t("settings.errorAuthenticatorCode");
  if (text.includes("last_passkey")) return t("settings.lastPasskeyError");
  if (text.includes("passkey_cancelled")) return t("settings.errorPasskeyCancelled");
  if (text.includes("too_many_attempts")) return t("settings.errorTooManyAttempts");
  if (text.includes("reauthentication_required")) return t("settings.errorConfirmFirst");
  if (text.includes("password_too_common")) return t("onboarding.passwordStrengthCommon");
  if (text.includes("password_too_short")) return COPY.passwordTooShort;
  if (text.includes("current_device")) return t("settings.errorCurrentDevice");
  if (text.includes("invalid_pin")) return t("settings.errorPin");
  return t("common.errorGeneric");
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
    else if (!verification) return setError(t("settings.sendCodeFirst"));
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
          <div className="privacy-methods" role="radiogroup" aria-label={t("settings.howToConfirm")}>
            {options.methods.map((m) => (
              <label key={m}><input type="radio" name="security-reauth" checked={method === m} onChange={() => { setMethod(m); setCode(""); setError(""); }} />
                {m === "passkey" ? t("settings.methodPasskey") : m === "authenticator" ? t("settings.methodAuthenticator") : t("settings.methodEmail")}</label>
            ))}
          </div>
        ) : null}
        {method === "passkey" ? <p className="privacy-small">{t("settings.passkeyBrowserNote")}</p> : <>
          {method === "email" ? <button type="button" className="button outline" disabled={!options} onClick={() => void sendCode()}>
            {verification ? t("settings.sendNewCode") : options?.email ? t("settings.sendCodeTo", { email: options.email }) : t("settings.sendCodeToYourEmail")}</button> : null}
          <label className="privacy-field">
            <span>{method === "email" ? t("settings.codeFromEmail") : t("settings.codeFromAuthenticator")}</span>
            <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.currentTarget.value.replace(/\D/g, ""))} />
          </label>
        </>}
        {error ? <p className="privacy-error" role="alert">{error}</p> : null}
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose} disabled={busy}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={busy || !options || (method !== "passkey" && code.length !== 6)}>{busy ? t("settings.confirming") : t("settings.confirm")}</button>
        </div>
      </form>
    </Modal>
  );
}

type Dialog =
  | { kind: "sign-out"; device: SecurityDevice }
  | { kind: "sign-out-others" }
  | { kind: "password" }
  | { kind: "authenticator-reset"; email: string }
  | { kind: "backup-replace" }
  | { kind: "backup-codes"; codes: string[] }
  | { kind: "passkey-rename" | "passkey-remove"; key: SecurityPasskey; label: string }
  | { kind: "recovery-key"; key: string }
  | null;

export interface SecuritySettingsProps {
  security?: SecurityBackend;
}

export default function SecuritySettings({ security }: SecuritySettingsProps) {
  const mode = security?.mode() ?? "guest";
  const account = mode !== "guest" && !!security;
  const [devices, setDevices] = useState<SecurityDevice[] | null>(null);
  const [passkeys, setPasskeys] = useState<SecurityPasskey[]>([]);
  const [backupCount, setBackupCount] = useState<number | null>(null);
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
      const [list, hasKey, state, keys, count] = await Promise.all([
        security!.devices(), security!.recoveryKey(), security!.protection(), security!.passkeys(), security!.backupCodeCount(),
      ]);
      setBackupCount(count);
      setPasskeys(keys);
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

  function generateBackupCodes() {
    setDialog(null);
    void guarded(async () => {
      const codes = await security!.replaceBackupCodes();
      setBackupCount(codes.length);
      setDialog({ kind: "backup-codes", codes });
    });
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
          <ul className="security-devices" aria-label={t("settings.signedInDevices")}>
            {(devices ?? []).map((device) => (
              <li key={device.id} data-security-device={device.id}>
                <div>
                  <span className="name">{device.label}</span>
                  {device.current && device.label !== COPY.thisDevice ? <span className="this-device">{COPY.thisDevice}</span> : null}
                  <span className="meta">{deviceLine(device)}</span>
                </div>
                {device.current ? null : (
                  <button type="button" className="button outline" aria-label={t("settings.securitySignOutDevice", { device: device.label })} disabled={busy}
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
              notify(t("settings.securityPasskeyAdded"));
              await refresh();
            })}>{COPY.addPasskey}</button>
            {mode === "account" && protection?.authenticatorEnrolled && protection.email ? (
              <button type="button" className="button outline" disabled={busy}
                onClick={() => setDialog({ kind: "authenticator-reset", email: protection.email! })}>
                {t("onboarding.resetWithAuthenticator")}
              </button>
            ) : null}
          </div>
          {passkeys.length ? <ul className="security-devices">
            {passkeys.map((key, index) => {
              const label = key.name ?? t("settings.passkeyDefault", { number: String(index + 1) });
              return <li key={key.id}>
                <span className="name">{label}</span>
                <div className="security-actions">
                  <button type="button" className="button outline" disabled={busy}
                    onClick={() => setDialog({ kind: "passkey-rename", key, label })}>{t("settings.passkeyRename")}</button>
                  <button type="button" className="button outline" disabled={busy}
                    onClick={() => setDialog({ kind: "passkey-remove", key, label })}>{t("settings.passkeyRemove")}</button>
                </div>
              </li>;
            })}
          </ul> : null}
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
        <section aria-labelledby="security-backup-title">
          <h3 id="security-backup-title">{t("settings.backupCodesTitle")}</h3>
          <p className="note">{t("settings.backupCodesNote")}</p>
          {backupCount !== null ? <p className="note">{t("settings.backupCodesRemaining", { count: backupCount })}</p> : null}
          <button type="button" className="button outline" disabled={busy || backupCount === null}
            onClick={() => backupCount ? setDialog({ kind: "backup-replace" }) : generateBackupCodes()}>
            {t(backupCount ? "settings.backupCodesReplace" : "settings.backupCodesCreate")}
          </button>
        </section>
        <section aria-labelledby="security-alerts-title">
          <h3 id="security-alerts-title">{COPY.alertsTitle}</h3>
          <p className="note">{COPY.alertsNote}</p>
        </section>
      </> : <p className="note" data-security-guest>{COPY.guestNote}</p>}
      <AppLockSettings />
      <p className="status" role="status">{status}</p>

      {dialog?.kind === "sign-out" || dialog?.kind === "sign-out-others" ? (
        <Modal className="privacy-dialog" aria-label={dialog.kind === "sign-out" ? t("settings.securitySignOutQuestion", { device: dialog.device.label }) : COPY.signOutOthersQuestion}
          onClose={() => setDialog(null)} data-component="SecuritySignOut">
          <h2>{dialog.kind === "sign-out" ? t("settings.securitySignOutQuestion", { device: dialog.device.label }) : COPY.signOutOthersQuestion}</h2>
          <p>{COPY.signOutExplain}</p>
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={() => setDialog(null)}>{t("common.cancel")}</button>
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
      {dialog?.kind === "backup-replace" ? (
        <Modal className="privacy-dialog" aria-label={t("settings.backupCodesReplace")} onClose={() => setDialog(null)}>
          <h2>{t("settings.backupCodesReplace")}</h2>
          <p>{t("settings.backupCodesReplaceNote")}</p>
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={() => setDialog(null)}>{t("common.cancel")}</button>
            <button type="button" className="button primary" onClick={generateBackupCodes}>{t("settings.backupCodesReplace")}</button>
          </div>
        </Modal>
      ) : null}
      {dialog?.kind === "backup-codes" ? (
        <Modal className="privacy-dialog" aria-label={t("settings.backupCodesSave")} onClose={() => setDialog(null)}>
          <h2>{t("settings.backupCodesSave")}</h2>
          <p>{t("settings.backupCodesShownOnce")}</p>
          <ul className="security-backup-codes">{dialog.codes.map((code) => <li key={code}><code>{code}</code></li>)}</ul>
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={() => {
              void navigator.clipboard.writeText(dialog.codes.join("\n")).catch(() => setStatus(t("common.errorGeneric")));
            }}>{t("common.copy")}</button>
            <button type="button" className="button primary" onClick={() => setDialog(null)}>{t("common.done")}</button>
          </div>
        </Modal>
      ) : null}
      {dialog?.kind === "passkey-rename" || dialog?.kind === "passkey-remove" ? (
        <PasskeyDialog key={dialog.key.id} rename={dialog.kind === "passkey-rename"}
          label={dialog.label} onClose={() => setDialog(null)} onSubmit={(name) => {
            const target = dialog;
            setDialog(null);
            void guarded(async () => {
              if (target.kind === "passkey-rename") await security!.renamePasskey(target.key.id, name);
              else await security!.removePasskey(target.key.id);
              await refresh();
            });
          }} />
      ) : null}
      {dialog?.kind === "authenticator-reset" ? (
        <Modal className="privacy-dialog" aria-label={t("onboarding.resetWithAuthenticator")} onClose={() => setDialog(null)}>
          <h2>{t("onboarding.resetWithAuthenticator")}</h2>
          <Recover authenticatorOnly initialEmail={dialog.email} onBack={() => setDialog(null)} />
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

function PasskeyDialog({ rename, label, onSubmit, onClose }: {
  rename: boolean; label: string; onSubmit: (name: string) => void; onClose: () => void;
}) {
  const [name, setName] = useState(label);
  const title = t(rename ? "settings.passkeyRename" : "settings.passkeyRemove");
  return (
    <Modal className="privacy-dialog" aria-label={title} onClose={onClose}>
      <form onSubmit={(event) => {
        event.preventDefault();
        if (!rename || name.trim()) onSubmit(name.trim());
      }}>
        <h2>{title}</h2>
        {rename ? <label className="privacy-field">{t("settings.passkeyName")}
          <input value={name} onChange={(event) => setName(event.target.value)} maxLength={64} required />
        </label> : <><p>{label}</p><p>{t("settings.passkeyRemoveNote")}</p></>}
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
          <button type="submit" className={rename ? "button primary" : "button danger"} disabled={rename && !name.trim()}>{title}</button>
        </div>
      </form>
    </Modal>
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
        if (password !== repeat) return setError(COPY.passwordsDiffer);
        void passwordProblem(password).then((problem) => {
          if (problem) setError(problem);
          else onSave(password);
        }, () => setError(t("errors.serverUnreachable")));
      }}>
        <label className="privacy-field"><span>{COPY.newPassword}</span>
          <input type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.currentTarget.value)} /></label>
        <PasswordStrength password={password} />
        <label className="privacy-field"><span>{t("onboarding.confirmPassword")}</span>
          <input type="password" autoComplete="new-password" value={repeat} onChange={(e) => setRepeat(e.currentTarget.value)} /></label>
        {error ? <p className="privacy-error" role="alert">{error}</p> : null}
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
          <button type="submit" className="button primary">{COPY.changePassword}</button>
        </div>
      </form>
    </Modal>
  );
}

/** "Immediately", "After 5 minutes", "After 1 hour" (Apple `AppLockAfter.label`). */
export function lockAfterLabel(seconds: number) {
  if (seconds <= 0) return t("settings.lockImmediately");
  return seconds % 3600 === 0 ? t("settings.lockAfterHours", { count: seconds / 3600 }) : t("settings.lockAfterMinutes", { count: Math.round(seconds / 60) });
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
    if (!/^\d{6,12}$/.test(pin)) return setError(t("settings.errorPin"));
    if (pin !== repeat) return setError(t("settings.pinsDiffer"));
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
          {LOCK_AFTER.map((option) => <option key={option.seconds} value={option.seconds}>{lockAfterLabel(option.seconds)}</option>)}
        </select>
      </label>
      {choosing && !lock.enabled ? (
        <form className="security-pin" onSubmit={(event) => void save(event)} noValidate aria-label={t("settings.choosePin")}>
          <label className="privacy-field"><span>{t("settings.pin")}</span>
            <input type="password" inputMode="numeric" autoComplete="new-password" maxLength={12} value={pin} onChange={(e) => setPin(e.currentTarget.value.replace(/\D/g, ""))} /></label>
          <label className="privacy-field"><span>{t("settings.repeatPin")}</span>
            <input type="password" inputMode="numeric" autoComplete="new-password" maxLength={12} value={repeat} onChange={(e) => setRepeat(e.currentTarget.value.replace(/\D/g, ""))} /></label>
          {error ? <p className="privacy-error" role="alert">{error}</p> : null}
          <div className="security-actions">
            <button type="button" className="button outline" onClick={() => { setChoosing(false); setError(""); }}>{t("common.cancel")}</button>
            <button type="submit" className="button primary">{t("settings.turnOn")}</button>
          </div>
        </form>
      ) : null}
      <p className="note">{COPY.appLockWebNote}</p>
    </section>
  );
}
