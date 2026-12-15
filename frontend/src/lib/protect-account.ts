/** Shared copy for recovery-key setup and the warning before sign-out. */
import type { AccountProtection } from "./backend/types";
import { t } from "#lib/i18n";

/** The card and dialog wording (getters: translated when read, never at import). */
export const PROTECT_COPY = {
  get body() { return t("privacy.protectBody"); },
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
export function isProtected(p: Pick<AccountProtection, "passkeys" | "recoveryKey">) {
  return p.recoveryKey || p.passkeys > 0;
}


export function recoveryPromptDeferred(lastPromptAt: number, now = Date.now()): boolean {
  return lastPromptAt > 0 && now - lastPromptAt < DAY;
}
