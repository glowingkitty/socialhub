import { t, useLanguage } from "#lib/i18n";
import InterestsEditor from "./InterestsEditor";
import "./ProfileInterestsStep.css";

interface Props {
  /** Position in signup when the full set of onboarding steps is available. */
  step?: { index: number; total: number };
  onDone: () => void;
}

/** The optional interests step right after signup: skip, or pick a few and save. */
export default function ProfileInterestsStep({ step, onDone }: Props) {
  useLanguage();
  return (
    <div className="profile-photos-step profile-interests-step" data-component="ProfileInterestsStep">
      <p className="pps-progress">{step ? t("interests.stepProgress", { index: step.index, total: step.total }) : t("interests.optional")}</p>
      <h2 id="profile-interests-title">{t("interests.stepTitle")}</h2>
      <p className="pps-lead">{t("interests.stepLead")}</p>
      <InterestsEditor saveLabel={t("interests.saveAndContinue")} onSaved={onDone}>
        <button type="button" className="button outline" onClick={onDone}>{t("interests.skipForNow")}</button>
      </InterestsEditor>
      <p className="pps-later">{t("interests.changeLater")}</p>
    </div>
  );
}
