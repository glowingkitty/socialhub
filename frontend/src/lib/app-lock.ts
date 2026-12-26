/**
 * App lock in this browser (docs/specs/account-security.md "App lock"): off by default. When on,
 * SocialHub is covered after the chosen time without use or in the background, and opens again
 * with a PIN of 6 to 12 digits. The PIN is kept only here, as a check value from the core
 * (Argon2id; the fixture demo uses WebCrypto). It hides the app; it adds no encryption.
 * Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/AppLockPolicy.swift and
 * apple/SocialHub/Sources/Features/Security/AppLock.swift (Face ID, Touch ID or passcode).
 */
import { observable } from "./store";
import { backend } from "./backend";

/** Same key as the Apple app's setting. */
export const APP_LOCK_KEY = "socialhub-app-lock";
/** The "Lock after" choices; labels come from AppLockPinSheet `lockAfterLabel`. */
export const LOCK_AFTER = [
  { seconds: 0 },
  { seconds: 60 },
  { seconds: 300 },
  { seconds: 900 },
  { seconds: 3600 },
] as const;
export const DEFAULT_LOCK_AFTER = 300;

export interface AppLockSettings {
  enabled: boolean;
  afterSeconds: number;
  pin?: { salt: string; hash: string };
}

function read(): AppLockSettings {
  try {
    const value = JSON.parse(localStorage.getItem(APP_LOCK_KEY) ?? "null") as AppLockSettings | null;
    if (value && typeof value.enabled === "boolean") return { enabled: value.enabled && !!value.pin, afterSeconds: Number(value.afterSeconds) || 0, pin: value.pin };
  } catch {
  }
  return { enabled: false, afterSeconds: DEFAULT_LOCK_AFTER };
}
function write(settings: AppLockSettings) {
  try {
    localStorage.setItem(APP_LOCK_KEY, JSON.stringify(settings));
  } catch {
  }
}

export const appLock = observable({
  settings: read(),
  locked: false,
  failures: 0,
  /** Unix ms before which no PIN is tried (after too many wrong ones). */
  waitUntil: 0,
});

/** Whether the lock is due: in the background or unused for at least the chosen time. */
export function lockDue(lastActive: number, now: number, afterSeconds: number) {
  return now - lastActive >= afterSeconds * 1000;
}

/** Lockdown asks for a code (LD-12): this browser can keep one and has none yet. */
export const needsAppCode = () => !!backend().appLockPin && !appLock.settings.enabled;

export async function enableAppLock(pin: string, afterSeconds: number) {
  const store = backend().appLockPin;
  if (!store) throw new Error("app_lock_unavailable");
  const stored = await store.hash(pin);
  appLock.settings = { enabled: true, afterSeconds, pin: stored };
  write(appLock.settings);
}
export function disableAppLock() {
  appLock.settings = { enabled: false, afterSeconds: appLock.settings.afterSeconds };
  appLock.locked = false;
  appLock.failures = 0;
  write(appLock.settings);
}
export function setLockAfter(afterSeconds: number) {
  appLock.settings = { ...appLock.settings, afterSeconds };
  write(appLock.settings);
}
/** The lock screen's PIN: `ok`, `wrong` or `wait` (seconds to wait in `appLock.waitUntil`). */
export async function unlockWithPin(pin: string): Promise<"ok" | "wrong" | "wait"> {
  const store = backend().appLockPin;
  const stored = appLock.settings.pin;
  if (!store || !stored) {
    appLock.locked = false;
    return "ok";
  }
  if (Date.now() < appLock.waitUntil) return "wait";
  if (await store.verify(pin, stored)) {
    appLock.locked = false;
    appLock.failures = 0;
    appLock.waitUntil = 0;
    lastActive = Date.now();
    return "ok";
  }
  appLock.failures += 1;
  const seconds = await store.delay(appLock.failures);
  appLock.waitUntil = seconds ? Date.now() + seconds * 1000 : 0;
  return seconds ? "wait" : "wrong";
}
/** "Log out" on the lock screen: the PIN is forgotten with the session. */
export function forgetAppLock() {
  try {
    localStorage.removeItem(APP_LOCK_KEY);
  } catch {
  }
  appLock.settings = { enabled: false, afterSeconds: DEFAULT_LOCK_AFTER };
  appLock.locked = false;
  appLock.failures = 0;
  appLock.waitUntil = 0;
}

let lastActive = Date.now();
let hiddenAt: number | null = null;
let started = false;
function check() {
  // "Immediately" locks when the page is left (below), not while it is being looked at.
  if (!appLock.settings.enabled || appLock.locked || !appLock.settings.afterSeconds) return;
  if (lockDue(lastActive, Date.now(), appLock.settings.afterSeconds)) appLock.locked = true;
}
/** Lock on load when on, then watch use and the page being hidden. */
export function startAppLock() {
  if (started || typeof window === "undefined") return;
  started = true;
  if (appLock.settings.enabled) appLock.locked = true;
  const active = () => {
    if (!appLock.locked) lastActive = Date.now();
  };
  for (const event of ["pointerdown", "keydown", "wheel", "touchstart"]) window.addEventListener(event, active, { passive: true, capture: true });
  document.addEventListener("visibilitychange", () => {
    if (!appLock.settings.enabled) return;
    if (document.visibilityState === "hidden") hiddenAt = Date.now();
    else if (hiddenAt !== null) {
      if (lockDue(hiddenAt, Date.now(), appLock.settings.afterSeconds)) appLock.locked = true;
      hiddenAt = null;
    }
  });
  window.setInterval(check, 5000);
}
