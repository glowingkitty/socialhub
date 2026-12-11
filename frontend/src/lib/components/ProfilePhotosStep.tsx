import type { InkStroke } from "#lib/drawing";
import type { FormEvent } from "react";
import type { ProfileImagePickerState } from "#lib/profile-images";
import type { CropPoint } from "#lib/profile-crop";
import ProfileImagePicker from "./ProfileImagePicker";
import PrivateNameField from "./PrivateNameField";
import { signupProgress } from "#lib/signup-steps";
import { t, useLanguage } from "#lib/i18n";
import "./ProfilePhotosStep.css";

interface Common {
  state: ProfileImagePickerState;
  onChoose: (file: File) => void;
  onSave: (point?: CropPoint, strokes?: InkStroke[]) => void;
  onRemove: () => void;
  /** Cancel a crop (back to the saved photo). */
  onCancel?: () => void;
  /** Next step (or finish). The private step saves the name first. */
  onContinue: () => void;
  /** Position in the signup steps (lib/signup-steps.ts); defaults to this kind's place there. */
  step?: { index: number; total: number };
}
/**
 * Step 1, the private profile: the private name (required) together with the private photo
 * (optional). Step 2, the public photo (optional). Step 3, interests (ProfileInterestsStep).
 */
type Props = Common & (
  | { kind: "private"; name: string; onNameChange: (name: string) => void; nameError: string; saving: boolean }
  | { kind: "public"; /** Go on without a public photo. */ onSkip: () => void }
);

/**
 * The steps right after signup: first how you introduce yourself (private name and photo, for
 * people you meet), then the public photo. Only the private name is required; everything can be
 * changed later in Edit profile.
 */
export default function ProfilePhotosStep(props: Props) {
  useLanguage();
  const { state, onChoose, onSave, onRemove, onCancel, onContinue } = props;
  const step = props.step ?? signupProgress(props.kind);
  const busy = state.step === "preparing" || state.step === "checking";
  if (props.kind === "private") {
    function submit(event: FormEvent) {
      event.preventDefault();
      if (!busy && !(props.kind === "private" && props.saving)) onContinue();
    }
    return (
      <form className="profile-photos-step" onSubmit={submit} noValidate data-component="ProfilePhotosStep">
        <p className="pps-progress" data-component="ProfilePhotosStep">{t("profile.stepProgressPrivate", { index: step.index, total: step.total })}</p>
        <h2 id="profile-photos-title" data-component="ProfilePhotosStep">{t("profile.stepTitlePrivate")}</h2>
        <p className="pps-lead" data-component="ProfilePhotosStep">{t("profile.stepLeadPrivate")}</p>
        <PrivateNameField value={props.name} onChange={props.onNameChange} error={props.nameError} disabled={props.saving} autoFocus />
        <ProfileImagePicker kind="private" state={state} onChoose={onChoose} onSave={onSave} onRemove={onRemove} onCancel={onCancel} />
        <p className="pps-later" data-component="ProfilePhotosStep">{t("profile.stepLaterPrivate")}</p>
        <div className="pps-actions" data-component="ProfilePhotosStep">
          <button type="submit" className="button primary" disabled={busy || props.saving} data-component="ProfilePhotosStep">
            {props.saving ? t("profile.saving") : t("common.continue")}
          </button>
        </div>
      </form>
    );
  }
  return (
    <div className="profile-photos-step" data-component="ProfilePhotosStep">
      <p className="pps-progress" data-component="ProfilePhotosStep">{t("profile.stepProgressOptional", { index: step.index, total: step.total })}</p>
      <h2 id="profile-photos-title" data-component="ProfilePhotosStep">{t("profile.stepTitlePublic")}</h2>
      <p className="pps-lead" data-component="ProfilePhotosStep">{t("profile.stepLeadPublic")}</p>
      <ProfileImagePicker kind="public" state={state} onChoose={onChoose} onSave={onSave} onRemove={onRemove} onCancel={onCancel} />
      <p className="pps-later" data-component="ProfilePhotosStep">{t("profile.stepLaterPublic")}</p>
      <div className="pps-actions" data-component="ProfilePhotosStep">
        {state.step === "done" ? (
          <button type="button" className="button primary" onClick={onContinue} data-component="ProfilePhotosStep">{t("common.continue")}</button>
        ) : (
          <button type="button" className="button outline" disabled={busy} onClick={props.onSkip} data-component="ProfilePhotosStep">{t("profile.skipForNow")}</button>
        )}
      </div>
    </div>
  );
}
