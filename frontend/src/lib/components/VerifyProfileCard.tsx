/**
 * "Verify your profile": a gentle recommendation on the own profile, with the same check mark
 * as the Verified badge. After a verified person's new private picture couldn't be confirmed as
 * the same person (`replaced`), it asks to verify again and offers to restore the previous
 * picture (kept 30 days) when there is one. Hiding it keeps verification in the settings menu.
 * Apple: `VerifyProfileCardView`.
 */
import { VerifiedMark } from "./VerifiedBadge";
import "./VerifyProfileCard.css";
import { t } from "#lib/i18n";

export interface VerifyProfileCardProps {
  /** The verification expired (older than 12 months): the card asks to renew it. */
  expired?: boolean;
  /** The badge was removed because the new private picture couldn't be confirmed as you. */
  replaced?: boolean;
  /** A previous picture can be restored (with its badge, if `previousVerified`). */
  canRestore?: boolean;
  restoring?: boolean;
  onVerify: () => void;
  onRestore?: () => void;
  onHide: () => void;
}

export default function VerifyProfileCard({ expired = false, replaced = false, canRestore = false, restoring = false, onVerify, onRestore, onHide }: VerifyProfileCardProps) {
  const title = replaced ? t("verification.cardReplacedTitle") : expired ? t("verification.cardExpiredTitle") : t("verification.introTitle");
  const text = replaced
    ? t("verification.cardReplacedBody")
    : expired
      ? t("verification.cardExpiredBody")
      : t("verification.cardBody");
  return (
    <section className="verify-card" aria-labelledby="verify-card-title" data-component="VerifyProfileCard">
      <span className="verify-card-icon" aria-hidden="true"><VerifiedMark /></span>
      <div className="verify-card-text">
        <h2 id="verify-card-title">{title}</h2>
        <p>{text}</p>
      </div>
      <div className="verify-card-actions">
        <button type="button" className="button primary" onClick={onVerify}>{replaced ? t("verification.verifyAgain") : t("verification.verify")}</button>
        {replaced && canRestore && onRestore ? (
          <button type="button" className="button outline" onClick={onRestore} disabled={restoring}>
            {restoring ? t("verification.restoring") : t("verification.restorePrevious")}
          </button>
        ) : null}
        {replaced ? null : <button type="button" className="button outline" onClick={onHide}>{t("verification.notNow")}</button>}
      </div>
      <button type="button" className="verify-card-hide" aria-label={t("verification.a11yHideCard")} onClick={onHide}>×</button>
    </section>
  );
}
