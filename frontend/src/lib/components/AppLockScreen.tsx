/**
 * The app-lock screen (docs/specs/account-security.md "App lock"): covers SocialHub until the
 * PIN is entered. "Log out" signs this browser out and clears it (the PIN goes with it).
 * Apple counterpart: apple/SocialHub/Sources/Features/Security/AppLock.swift (Face ID, Touch ID
 * or the device passcode instead of a PIN).
 */
import { useEffect, useRef, useState, type FormEvent } from "react";
import Modal from "#lib/Modal";
import { useStore } from "#lib/store";
import { backend } from "#lib/backend";
import { appLock, forgetAppLock, unlockWithPin } from "#lib/app-lock";
import { t } from "#lib/i18n";
import "./AppLockScreen.css";

export default function AppLockScreen() {
  useStore();
  const [pin, setPin] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [now, setNow] = useState(Date.now());
  const input = useRef<HTMLInputElement>(null);
  const locked = appLock.locked;
  const waiting = appLock.waitUntil > now;
  useEffect(() => {
    if (!locked) return;
    input.current?.focus();
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [locked]);
  if (!locked) return null;

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (busy || waiting) return;
    setBusy(true);
    const result = await unlockWithPin(pin);
    setBusy(false);
    setPin("");
    setNow(Date.now());
    if (result === "wrong") setError(t("settings.wrongPin"));
    else if (result === "wait") setError(t("settings.tooManyPins"));
    else setError("");
  }
  async function logOut() {
    setBusy(true);
    const out = backend().appLockPin?.logOut;
    forgetAppLock();
    if (out) await out().catch(() => {});
    location.assign("/");
  }
  const seconds = Math.max(0, Math.ceil((appLock.waitUntil - now) / 1000));
  return (
    // A modal <dialog> on the top layer: above any other open dialog, and everything else inert.
    <Modal className="app-lock-screen" aria-labelledby="app-lock-title" animateOpening={false} data-component="AppLockScreen">
      <form onSubmit={(event) => void submit(event)} noValidate>
        <svg viewBox="0 0 24 24" width="40" height="40" aria-hidden="true"><path d="M7 10V7.5a5 5 0 0 1 10 0V10M6 10h12v10H6zM12 14v2.5" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" /></svg>
        <h2 id="app-lock-title">{t("settings.lockedTitle")}</h2>
        <label>
          <span>{t("settings.pin")}</span>
          <input ref={input} type="password" inputMode="numeric" autoComplete="off" maxLength={12} value={pin}
            disabled={waiting} onChange={(event) => setPin(event.currentTarget.value.replace(/\D/g, ""))} />
        </label>
        {error ? <p className="app-lock-error" role="alert">{error}{waiting ? <>{" "}{t("settings.tryAgainIn", { seconds })}</> : null}</p> : null}
        <button type="submit" className="button primary" disabled={busy || waiting || pin.length < 6}>{t("settings.unlock")}</button>
        <button type="button" className="button outline" disabled={busy} onClick={() => void logOut()}>{t("settings.logOut")}</button>
      </form>
    </Modal>
  );
}
