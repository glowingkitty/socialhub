import InterestsEditor from "./InterestsEditor";
import "./ProfileInterestsStep.css";

interface Props {
  /** Position in signup when the full set of onboarding steps is available. */
  step?: { index: number; total: number };
  onDone: () => void;
}

/** The optional interests step right after signup: skip, or pick a few and save. */
export default function ProfileInterestsStep({ step, onDone }: Props) {
  return (
    <div className="profile-photos-step profile-interests-step" data-component="ProfileInterestsStep">
      <p className="pps-progress">{step ? `Step ${step.index} of ${step.total} · optional` : "Optional"}</p>
      <h2 id="profile-interests-title">What are you into?</h2>
      <p className="pps-lead">Pick a few interests so people can see what you have in common. Choose for each one whether everyone or only people you’ve met see it.</p>
      <InterestsEditor saveLabel="Save and continue" onSaved={onDone}>
        <button type="button" className="button outline" onClick={onDone}>Skip for now</button>
      </InterestsEditor>
      <p className="pps-later">You can change them any time in Edit profile.</p>
    </div>
  );
}
