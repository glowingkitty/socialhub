/**
 * "Verify your profile": a gentle recommendation on the own profile. Hiding it keeps
 * verification in the settings menu. Apple: `VerifyProfileCardView`.
 */
import "./VerifyProfileCard.css";

export interface VerifyProfileCardProps {
  /** The verification expired (older than 12 months): the card asks to renew it. */
  expired?: boolean;
  onVerify: () => void;
  onHide: () => void;
}

export default function VerifyProfileCard({ expired = false, onVerify, onHide }: VerifyProfileCardProps) {
  return (
    <section className="verify-card" aria-labelledby="verify-card-title" data-component="VerifyProfileCard">
      <div className="verify-card-text">
        <h2 id="verify-card-title">{expired ? "Renew your verification" : "Verify your profile"}</h2>
        <p>{expired
          ? "Your badge ended after 12 months. A short face check shows people you’ve met that your private photo is still you."
          : "A short face check shows people you’ve met that your private photo is really you. It runs on this device; no video or face data is saved."}</p>
      </div>
      <div className="verify-card-actions">
        <button type="button" className="button primary" onClick={onVerify}>Verify</button>
        <button type="button" className="button outline" onClick={onHide}>Not now</button>
      </div>
      <button type="button" className="verify-card-hide" aria-label="Hide verification suggestion" onClick={onHide}>×</button>
    </section>
  );
}
