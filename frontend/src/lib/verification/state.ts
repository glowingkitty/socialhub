/**
 * Profile verification, presentation state shared by the recommendation card on the own profile,
 * the settings menu entry and the flow dialog (mounted once in the app shell).
 *
 * - `status`: the own verification from the backend (live: the server; demo: this browser).
 * - `cardHidden`: the person dismissed the "Verify your profile" card. Kept in this browser
 *   (Apple: UserDefaults); verification stays reachable from the settings menu.
 */
import { backend } from "../backend";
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
  applyOwnBadge(status);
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
  return new Date(ms).toLocaleDateString(undefined, { day: "numeric", month: "long", year: "numeric" });
}
