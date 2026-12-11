/**
 * When to show "Protect your account so you never lose your chats" (docs/specs/login.md):
 * never at signup; once the account has something to lose (a connection) or is 7 days old,
 * and only while it has neither a passkey nor a recovery key. "Not now" shows it once more
 * after 7 days; signing out of an unprotected account asks again first. The answer is kept
 * per account in this browser (Apple: UserDefaults, same rules in `ProtectAccountPolicy`).
 */
import type { AccountProtection } from "./backend/types";
import { t } from "#lib/i18n";

/** The card and dialog wording (getters: translated when read, never at import). */
export const PROTECT_COPY = {
  get title() { return t("privacy.protectTitle"); },
  get body() { return t("privacy.protectBody"); },
  get primary() { return t("privacy.protectPrimary"); },
  get notNow() { return t("onboarding.notNow"); },
  get dialogTitle() { return t("privacy.protectDialogTitle"); },
  get passkeyTitle() { return t("onboarding.addPasskey"); },
  get passkeyNote() { return t("privacy.protectPasskeyNote"); },
  get recoveryTitle() { return t("privacy.protectRecoveryTitle"); },
  get recoveryNote() { return t("privacy.protectRecoveryNote"); },
  get signOutTitle() { return t("privacy.protectSignOutTitle"); },
  get signOutBody() { return t("privacy.protectSignOutBody"); },
  get signOutAnyway() { return t("privacy.protectSignOutAnyway"); },
  get done() { return t("privacy.protectionProtected"); },
};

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
