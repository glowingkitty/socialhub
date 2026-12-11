/**
 * How a chat or call describes its encryption (owner, 6 Dec 2026; docs/reports/post-quantum.md §8
 * "Showing the state"). The flag comes from the shared core (`post_quantum` in the chat list,
 * derived from this device's MLS group: hybrid X25519 + ML-KEM-768 for every member), never from
 * a fixed string. A chat that is still classical (someone on an outdated app) says "End-to-end
 * encrypted" and upgrades by itself once everyone has updated. Apple: SocialHubKit
 * `EncryptionLabel` (same wording, `privacy.encryption*` keys).
 */
import { createElement } from "react";
import { t, useLanguage } from "#lib/i18n";

export type EncryptedThing = "chat" | "call";

/** Short label: "Post-quantum end-to-end encrypted" or "End-to-end encrypted". */
export function encryptionLabel(postQuantum: boolean | undefined) {
  return postQuantum ? t("privacy.encryptionLabelPq") : t("privacy.encryptionLabel");
}

/** Lower-case form for use after "·" or inside a sentence. */
export function encryptionPhrase(postQuantum: boolean | undefined) {
  return postQuantum ? t("privacy.encryptionPhrasePq") : t("privacy.encryptionPhrase");
}

/** "This chat is post-quantum end-to-end encrypted." / "This call is end-to-end encrypted." */
export function encryptionSentence(thing: EncryptedThing, postQuantum: boolean | undefined) {
  if (thing === "call") return postQuantum ? t("privacy.encryptionCallPq") : t("privacy.encryptionCall");
  return postQuantum ? t("privacy.encryptionChatPq") : t("privacy.encryptionChat");
}

/** Shown under a classical chat: it moves to the hybrid suite on its own. */
export function upgradeHint() {
  return t("privacy.encryptionUpgradeHint");
}
function UpgradeHint() {
  useLanguage();
  return upgradeHint();
}
/** The same as an element for JSX (`{UPGRADE_HINT}`), translated when it renders. */
export const UPGRADE_HINT = createElement(UpgradeHint);
