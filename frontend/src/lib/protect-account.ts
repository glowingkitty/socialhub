/**
 * When to show "Protect your account so you never lose your chats" (docs/specs/login.md):
 * never at signup; once the account has something to lose (a connection) or is 7 days old,
 * and only while it has neither a passkey nor a recovery key. "Not now" shows it once more
 * after 7 days; signing out of an unprotected account asks again first. The answer is kept
 * per account in this browser (Apple: UserDefaults, same rules in `ProtectAccountPolicy`).
 */
import type { AccountProtection } from "./backend/types";

export const PROTECT_COPY = {
  title: "Protect your account so you never lose your chats",
  body: "Your chats are end-to-end encrypted. If you forget your password and lose this device, a passkey or a recovery key is the only way back in.",
  primary: "Protect my account",
  notNow: "Not now",
  dialogTitle: "Protect your account",
  passkeyTitle: "Add a passkey",
  passkeyNote: "Recommended. Your passkey is saved in your password manager (iCloud Keychain or Google Password Manager) and syncs to your other devices.",
  recoveryTitle: "Create a recovery key",
  recoveryNote: "A long key you save in your password manager, as a PDF or on paper. With it and your email you can always get back in.",
  signOutTitle: "Before you sign out",
  signOutBody: "Your account has no passkey or recovery key. If you forget your password, you can’t get back to your chats.",
  signOutAnyway: "Sign out anyway",
  done: "Your account is protected.",
} as const;

export const DAY = 86_400_000;
export type ProtectState = { dismissedAt?: number; reminded?: boolean };
export type ProtectAsk = "first" | "reminder" | null;

export function isProtected(p: Pick<AccountProtection, "passkeys" | "recoveryKey">) {
  return p.recoveryKey || p.passkeys > 0;
}

export function protectAsk(p: AccountProtection, state: ProtectState, now = Date.now()): ProtectAsk {
  if (isProtected(p)) return null;
  if (state.dismissedAt === undefined) {
    const age = p.createdAt ? now - Date.parse(p.createdAt) : 0;
    return p.hasConnections || age >= 7 * DAY ? "first" : null;
  }
  return !state.reminded && now - state.dismissedAt >= 7 * DAY ? "reminder" : null;
}

const key = (account: string) => `socialhub-protect-account:${account}`;
export function loadProtectState(account: string): ProtectState {
  try {
    return JSON.parse(localStorage.getItem(key(account)) ?? "{}") as ProtectState;
  } catch {
    return {};
  }
}
export function saveProtectState(account: string, state: ProtectState) {
  try {
    localStorage.setItem(key(account), JSON.stringify(state));
  } catch {
    /* private mode: the card may show again next time */
  }
}
/** "Not now": the first time starts the 7-day wait, the reminder ends the asking. */
export function dismissed(state: ProtectState, ask: ProtectAsk, now = Date.now()): ProtectState {
  return ask === "reminder" ? { ...state, reminded: true } : { dismissedAt: now };
}
