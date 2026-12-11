/**
 * Profile verification, presentation state shared by the recommendation card on the own profile,
 * the settings menu entry and the flow dialog (mounted once in the app shell).
 *
 * - `status`: the own verification from the backend (live: the server; demo: this browser).
 * - `cardHidden`: the person dismissed the "Verify your profile" card. Kept in this browser
 *   (Apple: UserDefaults); verification stays reachable from the settings menu.
 */
import { backend } from "../backend";
import { formatDate as formatInLanguage } from "../i18n/format";
import type { VerificationStatus } from "../backend/types";
import { demo } from "../demo";
import { observable } from "../store";

const HIDDEN_KEY = "socialhub.verifyCardHidden";

function readHidden() {
  try { return localStorage.getItem(HIDDEN_KEY) === "1"; } catch { return false; }
}

export const verification = observable({
  status: null as VerificationStatus | null,
  cardHidden: readHidden(),
  /** The badge was just removed because a new private picture couldn't be confirmed as you. */
  replaced: false,
  restoring: false,
  /** The flow dialog is open. */
  open: false,
});

/** The own profile shows the badge only while the verification counts. */
function applyOwnBadge(status: VerificationStatus | null) {
  if (status?.state === "verified" && status.verifiedAt && status.expiresAt) demo.me.verified = { at: status.verifiedAt, expires: status.expiresAt };
  else delete demo.me.verified;
}

export async function refreshVerification() {
  const b = backend().verification;
  if (!b) return;
  try {
    const status = await b.status();
    verification.status = status;
    applyOwnBadge(status);
  } catch {
    // Offline: keep what is shown.
  }
}

export function setVerified(status: VerificationStatus) {
  verification.status = status;
  if (status.state === "verified") verification.replaced = false;
  applyOwnBadge(status);
}

/**
 * After a private picture upload: a verified person's badge was removed (not clearly the same
 * person, unsure, no face or a failure). The card comes back even if it was hidden.
 */
export function pictureReplaced(outcome: string | undefined) {
  if (outcome === "removed") verification.replaced = true;
  // A new private picture without a badge: the card is how to get one.
  if (outcome === "removed" || outcome === "none") hideVerifyCard(false);
}

/** The card's "Verify again" state: just replaced here, or a kept previous picture on the server. */
export function replacedPicture(): boolean {
  const s = verification.status;
  if (s?.state === "verified") return false;
  return verification.replaced || !!s?.previous;
}

export async function restorePreviousPicture() {
  const b = backend().verification;
  if (!b?.restorePrevious || verification.restoring) return null;
  verification.restoring = true;
  try {
    const status = await b.restorePrevious();
    verification.replaced = false;
    setVerified(status);
    return status;
  } finally {
    verification.restoring = false;
  }
}

export function hideVerifyCard(hidden = true) {
  verification.cardHidden = hidden;
  try { localStorage.setItem(HIDDEN_KEY, hidden ? "1" : "0"); } catch { /* private mode: for this visit only */ }
}

export function openVerification() {
  verification.open = true;
}
export function closeVerification() {
  verification.open = false;
}

/** Whether the own profile shows the recommendation card. */
export function showVerifyCard(): boolean {
  const b = backend().verification;
  if (!b || verification.cardHidden) return false;
  if (b.blocker() === "account_required") return false;
  return verification.status?.state !== "verified";
}

export function formatDate(ms: number) {
  return formatInLanguage(ms, { day: "numeric", month: "long", year: "numeric" });
}
