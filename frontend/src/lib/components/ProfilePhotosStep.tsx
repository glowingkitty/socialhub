import type { InkStroke } from "#lib/drawing";
import { useRef, type FormEvent } from "react";
import type { ProfileImagePickerState } from "#lib/profile-images";
import type { CropPoint } from "#lib/profile-crop";
import type { Person } from "#lib/types";
import ProfileHeader from "./ProfileHeader";
import ProfileImagePicker from "./ProfileImagePicker";
import PrivateNameField from "./PrivateNameField";
import { ImageFileInput } from "./ImageUpload";
import { signupProgress } from "#lib/signup-steps";
import { t, useLanguage } from "#lib/i18n";
import { deviceWord } from "#lib/lockdown";
import "./ProfilePhotosStep.css";

interface Common {
  state: ProfileImagePickerState;
  /** Your own profile as it stands (personById("me")): the header shows it taking shape. */
  person: Person;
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
type Props = Common & (
  | {
    kind: "private"; name: string; onNameChange: (name: string) => void; nameError: string; saving: boolean;
    /** Lockdown is on (docs/specs/lockdown.md): name and face photo become optional. */
    lockdown: boolean;
    /** The quiet "rather not" button: a drawing instead, with Lockdown mode. */
    onRatherNot: () => void;
    /** Lockdown is on: choose or change the drawing. */
    onDraw?: () => void;
    /** The chosen drawing (an image address). */
    drawing?: string;
  }
  | { kind: "public"; /** Go on without a public photo. */ onSkip: () => void }
);

/**
 * The profile steps of signup (owner design, 23 Dec 2026): built from the real profile header,
 * so you watch your own profile take shape. First the public version (username and public
 * picture, what everyone sees), then the private one (the name you introduce yourself with and
 * a photo of your face, for people you've met). Tapping the picture adds or changes it.
 * Native: SignupProfileStepView.swift.
 */
export default function ProfilePhotosStep(props: Props) {
  useLanguage();
  const { state, onChoose, onSave, onRemove, onCancel, onContinue, person } = props;
  const input = useRef<HTMLInputElement>(null);
  const step = props.step ?? signupProgress(props.kind);
  const busy = state.step === "preparing" || state.step === "checking";
  const preview = state.step === "empty" || state.step === "preparing" ? "" : state.preview ?? "";
  // The crop editor and check results need the full picker; otherwise the header is the picker.
  const pickerOpen = state.step === "cropping" || state.step === "rejected";
  const isPrivate = props.kind === "private";
  // In Lockdown mode a drawing stands in for the face photo.
  const draw = props.kind === "private" && props.lockdown ? props.onDraw : undefined;
  const drawing = draw && props.kind === "private" ? props.drawing : undefined;
  const choose = () => { if (busy) return; if (draw) draw(); else input.current?.click(); };
  const shown: Person = isPrivate
    ? { ...person, privateName: props.name.trim() || undefined, name: props.name.trim() || person.name, avatar: drawing || preview }
    : { ...person, name: person.handle ? person.handle.replace(/^@/, "") : person.name, avatar: preview, privateName: undefined };
  const label = isPrivate ? t("profile.choosePrivatePhotoShort") : t("profile.choosePublicPhotoShort");
  const buttonLabel = t("profile.choosePhoto");

  const header = (
    <div className="pps-header" data-checking={state.step === "checking" || undefined}>
      <ProfileHeader person={shown} own={isPrivate} readOnly mediaEditable onEditPicture={choose} />
      <ImageFileInput ref={input} label={label} disabled={busy} onChoose={onChoose} />
    </div>
  );
  const pickerState = pickerOpen ? <ProfileImagePicker kind={props.kind} state={state} onChoose={onChoose} onSave={onSave} onRemove={onRemove} onCancel={onCancel} /> : null;
  const photoButton = !pickerOpen ? (
    <button type="button" className={drawing || (!draw && state.step === "done") ? "pps-photo-link" : "button primary pps-photo-button"} disabled={busy} onClick={choose} data-testid="pps-choose">
      {draw ? drawing ? t("drawings.changeDrawing") : t("drawings.chooseDrawing") : state.step === "checking" ? t("profile.checkingPhoto") : state.step === "done" ? t("profile.changePhoto") : buttonLabel}
    </button>
  ) : null;

  if (props.kind === "private") {
    const ready = (state.step === "done" || props.lockdown) && !busy && !props.saving;
    function submit(event: FormEvent) {
      event.preventDefault();
      if (ready) onContinue();
    }
    return (
      <form className="profile-photos-step" onSubmit={submit} noValidate data-step="private" data-component="ProfilePhotosStep">
        {header}
        <p className="pps-progress" data-component="ProfilePhotosStep">{props.lockdown ? t("profile.stepProgressPlain", { index: step.index, total: step.total }) : t("profile.stepProgressPrivate", { index: step.index, total: step.total })}</p>
        <h2 id="profile-photos-title" className="pps-title" data-component="ProfilePhotosStep">{draw ? t("drawings.stepTitle") : t("profile.stepTitleFace")}</h2>
        {pickerState}
        {photoButton}
        <PrivateNameField value={props.name} onChange={props.onNameChange} error={props.nameError} disabled={props.saving} />
        {draw ? null : <details className="pps-protect" data-component="ProfilePhotosStep">
          <summary><span>{t("profile.faceShortLine")}</span> <span className="pps-protect-link" data-testid="face-protect-link">{t("profile.faceProtectLink")}</span></summary>
          <p>{deviceWord() === "phone" ? t("profile.faceProtectBodyPhone") : t("profile.faceProtectBodyDevice")}</p>
        </details>}
        {props.lockdown ? <p className="pps-later" data-component="ProfilePhotosStep">{t("profile.faceLockdownNote")}</p> : null}
        <div className="pps-actions" data-component="ProfilePhotosStep">
          <button type="submit" className="button primary" disabled={!ready} data-component="ProfilePhotosStep">
            {props.saving ? t("profile.saving") : t("common.continue")}
          </button>
          {props.lockdown ? null : <button type="button" className="pps-rather-not" onClick={props.onRatherNot} disabled={props.saving} data-testid="face-rather-not" data-component="ProfilePhotosStep">
            {t("profile.faceRatherNot")}
          </button>}
        </div>
      </form>
    );
  }
  return (
    <div className="profile-photos-step" data-step="public" data-component="ProfilePhotosStep">
      {header}
      <p className="pps-progress" data-component="ProfilePhotosStep">{t("profile.stepProgressOptional", { index: step.index, total: step.total })}</p>
      <h2 id="profile-photos-title" className="pps-title" data-component="ProfilePhotosStep">{t("profile.stepTitlePublic")}</h2>
      {pickerState}
      {photoButton}
      <p className="pps-line" data-component="ProfilePhotosStep">{t("profile.publicShortLine")}</p>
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
