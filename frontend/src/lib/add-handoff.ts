/**
 * The refined "Share my profile" page (scan, add someone) hands what it found to the add-contact
 * page once, which goes on exactly as if it had been scanned, typed or opened there.
 */
import { queueConnectionScan } from "./connection-scan";
import { parseConnectionQr } from "./connection-qr";
import { parseContactLink, type ParsedContactLink } from "./contact-links";
import { socialHubPerson } from "./contact-input";
import { backend, REAL_BACKEND } from "./backend";
import { demo } from "./demo";
import { parseGroupInvite } from "./group-invite";
import { sectionHref } from "./navigation";
import { openPanel } from "./panels";
import { goto } from "./router";
import type { AccountSource, Person } from "./types";

export type AddHandoff =
  | { kind: "form" }
  | { kind: "code"; text: string }
  | { kind: "account"; parsed: ParsedContactLink; via: AccountSource }
  | { kind: "person"; person: Person };

let pending: AddHandoff | null = null;

export function openAddContact(handoff: AddHandoff) {
  pending = handoff;
  void goto(sectionHref("add_contact", { preservePanel: false }));
}

export function takeAddHandoff(): AddHandoff | null {
  const next = pending;
  pending = null;
  return next;
}

let scanFirst = false;

/**
 * The refined design has one page for codes, "Share my profile": adding a contact without anything
 * to go on from opens it at Scan, over People.
 */
export function openScanPage() {
  void goto(sectionHref("people", { preservePanel: false }), { replace: true, reset: false });
  scanFirst = true;
  void openPanel({ kind: "share" });
}

/** Whether the share page that opens now starts at Scan (once). */
export function takeScanFirst(): boolean {
  const next = scanFirst;
  scanFirst = false;
  return next;
}

/** Acts on a decoded QR code; false when it is nothing SocialHub can open (keep scanning). */
export function openScannedCode(text: string): boolean {
  const link = URL.canParse(text) ? new URL(text) : null;
  if (link && link.origin === window.location.origin && parseGroupInvite(link.pathname, link.hash)) {
    window.location.assign(link);
    return true;
  }
  const code = REAL_BACKEND && backend().connectionCodes ? parseConnectionQr(text) : null;
  if (code) {
    queueConnectionScan(code);
    return true;
  }
  const known = (!REAL_BACKEND && socialHubPerson(text, demo.people, window.location.origin)) || parseContactLink(text);
  if (known) openAddContact({ kind: "code", text });
  return !!known;
}
