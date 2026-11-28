import type { ProfileImageKind, ProfileImagePickerState } from "#lib/profile-images";
import ProfileImagePicker from "./ProfileImagePicker";
import "./ProfilePhotosStep.css";

interface Props {
  /** First the private photo, then the public one. */
  kind: ProfileImageKind;
  state: ProfileImagePickerState;
  onChoose: (file: File) => void;
  onSave: () => void;
  onRemove: () => void;
  /** Next step (or finish) without a photo of this kind. */
  onSkip: () => void;
  /** Next step (or finish) after the photo was saved. */
  onContinue: () => void;
}

const HEADINGS: Record<ProfileImageKind, { title: string; lead: string }> = {
  private: {
    title: "Add a photo of you",
    lead: "Your private photo is for people you’ve met, so they know it’s really you.",
  },
  public: {
    title: "Add a public photo",
    lead: "Your public photo is what everyone sees. It can be anything that feels like you.",
  },
};

/**
 * The optional photo steps right after signup (private, then public): encouraged, never
 * required. Both can be changed or removed later in Edit profile.
 */
export default function ProfilePhotosStep({ kind, state, onChoose, onSave, onRemove, onSkip, onContinue }: Props) {
  const heading = HEADINGS[kind];
  // Photos are steps 1 and 2; the interests step follows.
  const second = kind === "public";
  const busy = state.step === "preparing" || state.step === "checking";
  return (
    <div className="profile-photos-step" data-component="ProfilePhotosStep">
      <p className="pps-progress" data-component="ProfilePhotosStep">Step {second ? 2 : 1} of 3 · optional</p>
      <h2 id="profile-photos-title" data-component="ProfilePhotosStep">{heading.title}</h2>
      <p className="pps-lead" data-component="ProfilePhotosStep">{heading.lead}</p>
      <ProfileImagePicker kind={kind} state={state} onChoose={onChoose} onSave={onSave} onRemove={onRemove} />
      <p className="pps-later" data-component="ProfilePhotosStep">You can change or remove it any time in Edit profile.</p>
      <div className="pps-actions" data-component="ProfilePhotosStep">
        {state.step === "done" ? (
          <button type="button" className="button primary" onClick={onContinue} data-component="ProfilePhotosStep">Continue</button>
        ) : (
          <button type="button" className="button outline" disabled={busy} onClick={onSkip} data-component="ProfilePhotosStep">Skip for now</button>
        )}
      </div>
    </div>
  );
}
