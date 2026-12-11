/**
 * The subtle "verified profile" badge: the private photo was confirmed live on the owner's device
 * (docs/specs/profile-verification.md). Shown next to the name where the private photo is shown
 * (yourself and people you've met), never on public profiles. Original inline SVG.
 */
import { formatDate } from "#lib/verification/state";
import "./VerifiedBadge.css";
import { t } from "#lib/i18n";

/** The check mark itself (also on the "Verify your profile" card). */
export function VerifiedMark() {
  return (
    <svg className="verified-mark" viewBox="0 0 20 20" width="1em" height="1em" aria-hidden="true">
      <path className="verified-badge-seal" d="M10 1.5l2.1 1.6 2.6-.3 1 2.4 2.4 1-.3 2.6L19.4 10l-1.6 2.1.3 2.6-2.4 1-1 2.4-2.6-.3L10 18.5l-2.1-1.6-2.6.3-1-2.4-2.4-1 .3-2.6L.6 10l1.6-2.1-.3-2.6 2.4-1 1-2.4 2.6.3z" />
      <path className="verified-badge-check" d="M6.2 10.3l2.5 2.5 5.1-5.3" fill="none" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

export default function VerifiedBadge({ at }: { at?: number }) {
  const label = at ? t("verification.badgeConfirmedOn", { date: formatDate(at) }) : t("verification.badge");
  return (
    <span className="verified-badge" role="img" aria-label={label} title={label} data-component="VerifiedBadge">
      <VerifiedMark />
    </span>
  );
}
