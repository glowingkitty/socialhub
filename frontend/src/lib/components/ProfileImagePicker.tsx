import { useEffect, useId, useState, type ChangeEvent } from "react";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { PROFILE_PHOTO_ACCEPT } from "#lib/demo-post-media";
import { REJECTION_TEXT, type ProfileImageKind, type ProfileImagePickerState } from "#lib/profile-images";
import { AiLabel } from "./MediaBadges";
import PersonIcon from "./PersonIcon";
import { useAvatarSrc } from "#lib/use-avatar-src";
import { CENTER, type CropPoint } from "#lib/profile-crop";
import ProfileCropEditor from "./ProfileCropEditor";
import "./ProfileImagePicker.css";

interface Props {
  kind: ProfileImageKind;
  state: ProfileImagePickerState;
  onChoose: (file: File) => void;
  /** Prepare the square crop (only those pixels), check and save it; no crop: try the prepared one again. */
  onSave: (point?: CropPoint) => void;
  onRemove: () => void;
  /** Crop the saved picture again. */
  onReposition?: () => void;
  /** Back to the saved picture (cancel the crop). */
  onCancel?: () => void;
  /** Signup: a short line on why the photo helps (hidden in Edit profile). */
  intro?: boolean;
}

const COPY: Record<ProfileImageKind, { title: string; intro: string; alt: string }> = {
  private: {
    title: "Private photo",
    intro: "A clear photo of you helps people you’ve met recognise you.",
    alt: "Your private photo",
  },
  public: {
    title: "Public photo",
    intro: "This is the picture everyone sees on your profile.",
    alt: "Your public photo",
  },
};

/**
 * One profile image (private or public) for a signed-up account: choose a photo, crop it to a
 * square on this device (the circle shows what avatars show; only the square is uploaded), check
 * and save it once, then reposition, change or remove it. Rejections are shown inline under the
 * picker; the private photo carries the note on how it's protected.
 */
export default function ProfileImagePicker({ kind, state, onChoose, onSave, onRemove, onReposition, onCancel, intro = false }: Props) {
  const id = useId();
  const [guidelines, setGuidelines] = useState(false);
  const copy = COPY[kind];
  const [point, setPoint] = useState<CropPoint>(state.step === "cropping" ? state.point : CENTER);
  useEffect(() => {
    if (state.step === "cropping") setPoint(state.point);
  }, [state.step === "cropping" ? state.preview : ""]);
  const chosen = "preview" in state ? state.preview : undefined;
  // A 96 px circle: the medium size of a saved picture (docs/specs/profile-images.md "Sizes").
  const medium = useAvatarSrc(chosen ? { id: "me", name: "", avatar: chosen } : undefined, "medium");
  const preview = chosen ? medium || chosen : undefined;
  const busy = state.step === "preparing" || state.step === "checking";
  const retry = state.step === "rejected" && !!state.preview && (state.reason === "unavailable" || state.reason === "failed");
  function picked(event: ChangeEvent<HTMLInputElement>) {
    const file = event.currentTarget.files?.[0];
    event.currentTarget.value = "";
    if (file) onChoose(file);
  }
  const chooseLabel = state.step === "empty" || state.step === "preparing" ? "Choose a photo" : state.step === "done" ? "Change photo" : "Choose another";
  return (
    <section className={`profile-image-picker ${kind}`} aria-labelledby={`${id}-title`} data-step={state.step} data-component="ProfileImagePicker">
      {state.step === "cropping" ? (
        <ProfileCropEditor key={state.preview} className="pip-crop" src={state.preview} shape="picture" point={point} onChange={setPoint}
          label={`Crop your ${kind} photo`} alt={copy.alt} />
      ) : null}
      <div className="pip-avatar" data-component="ProfileImagePicker">
        {state.step === "cropping" ? null : preview ? (
          <img src={preview} alt={copy.alt} className={state.step === "checking" ? "checking" : ""} data-component="ProfileImagePicker" />
        ) : (
          <span className="pip-empty" aria-hidden="true" data-component="ProfileImagePicker"><PersonIcon /></span>
        )}
        {kind === "public" && state.step === "done" && state.ai ? <AiLabel compact className="pip-ai" /> : null}
        {state.step === "checking" ? <span className="pip-spinner" aria-hidden="true" data-component="ProfileImagePicker" /> : null}
      </div>
      <div className="pip-body" data-component="ProfileImagePicker">
        <h3 id={`${id}-title`} data-component="ProfileImagePicker">{copy.title}</h3>
        {intro ? <p className="pip-intro" data-component="ProfileImagePicker">{copy.intro}</p> : null}
        <p className="pip-status" role="status" data-component="ProfileImagePicker">
          {state.step === "preparing" ? "Preparing your photo…"
            : state.step === "cropping" ? "Drag and zoom. Only the square is uploaded; the circle is what your picture shows."
            : state.step === "checking" ? "Checking your photo…"
            : state.step === "done" ? (state.ai ? "Saved. It’s labelled “AI generated” for everyone." : "Saved.")
            : ""}
        </p>
        {state.step === "rejected" ? (
          <p className="pip-error" role="alert" data-component="ProfileImagePicker">
            {REJECTION_TEXT[state.reason]}
            {state.reason === "guidelines" ? (
              <> <button type="button" className="pip-link" onClick={() => setGuidelines(true)} data-component="ProfileImagePicker">Read the community guidelines</button></>
            ) : null}
          </p>
        ) : null}
        <div className="pip-actions" data-component="ProfileImagePicker">
          {state.step === "cropping" ? (
            <>
              <button type="button" className="button primary" onClick={() => onSave(point)} data-component="ProfileImagePicker">{state.fresh ? "Use this photo" : "Save position"}</button>
              {onCancel ? <button type="button" className="button outline" onClick={onCancel} data-component="ProfileImagePicker">Cancel</button> : null}
            </>
          ) : null}
          {retry ? (
            <button type="button" className="button primary" onClick={() => onSave()} data-component="ProfileImagePicker">Try again</button>
          ) : null}
          {state.step === "done" && onReposition ? (
            <button type="button" className="button outline" onClick={onReposition} aria-label={`Reposition ${copy.title.toLowerCase()}`} data-component="ProfileImagePicker">Reposition</button>
          ) : null}
          {state.step !== "cropping" ? <label className={["button", state.step === "empty" ? "primary" : "outline", "pip-choose", busy ? "disabled" : ""].filter(Boolean).join(" ")} data-component="ProfileImagePicker">
            <span aria-hidden="true">{chooseLabel}</span>
            <input type="file" accept={PROFILE_PHOTO_ACCEPT} className="sr-only" disabled={busy}
              aria-label={kind === "private" ? "Choose a private photo" : "Choose a public photo"} onChange={picked} />
          </label> : null}
          {state.step === "rejected" && onCancel ? (
            <button type="button" className="button outline" onClick={onCancel} data-component="ProfileImagePicker">Cancel</button>
          ) : null}
          {state.step === "done" ? (
            <button type="button" className="button outline" onClick={onRemove} aria-label={`Remove ${copy.title.toLowerCase()}`} data-component="ProfileImagePicker">Remove</button>
          ) : null}
        </div>
        <p className="pip-note" data-component="ProfileImagePicker">
          {kind === "private"
            ? "Checked once when you upload it, then end-to-end encrypted. Only people you’ve met can see it."
            : "Checked once when you upload it. Anyone can see it."}
        </p>
      </div>
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </section>
  );
}
