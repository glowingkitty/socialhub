import type { InkStroke } from "#lib/drawing";
import { useEffect, useId, useState } from "react";
import { LegalDialog } from "#lib/legal/LegalDocument";
import ImageUpload from "./ImageUpload";
import { REJECTION_TEXT, type ProfileImageKind, type ProfileImagePickerState } from "#lib/profile-images";
import { AiLabel } from "./MediaBadges";
import PersonIcon from "./PersonIcon";
import { useAvatarSrc } from "#lib/use-avatar-src";
import { CENTER, type CropPoint } from "#lib/profile-crop";
import ProfileCropEditor from "./ProfileCropEditor";
import { t, useLanguage } from "#lib/i18n";
import "./ProfileImagePicker.css";

interface Props {
  kind: ProfileImageKind;
  state: ProfileImagePickerState;
  onChoose: (file: File) => void;
  /** Prepare the square crop (only those pixels), check and save it; no crop: try the prepared one again. */
  onSave: (point?: CropPoint, strokes?: InkStroke[]) => void;
  onRemove: () => void;
  /** Crop the saved picture again. */
  onReposition?: () => void;
  /** Back to the saved picture (cancel the crop). */
  onCancel?: () => void;
  /** Signup: a short line on why the photo helps (hidden in Edit profile). */
  intro?: boolean;
}

const COPY = (kind: ProfileImageKind) => kind === "private"
  ? { title: t("profile.photoTitlePrivate"), intro: t("profile.photoIntroPrivate"), alt: t("profile.photoAltPrivate"),
    crop: t("profile.cropPrivatePhoto"), choose: t("profile.a11yChoosePrivatePhoto"), reposition: t("profile.a11yRepositionPrivatePhoto"),
    remove: t("profile.a11yRemovePrivatePhoto"), note: t("profile.photoNotePrivate") }
  : { title: t("profile.photoTitlePublic"), intro: t("profile.photoIntroPublic"), alt: t("profile.photoAltPublic"),
    crop: t("profile.cropPublicPhoto"), choose: t("profile.a11yChoosePublicPhoto"), reposition: t("profile.a11yRepositionPublicPhoto"),
    remove: t("profile.a11yRemovePublicPhoto"), note: t("profile.photoNotePublic") };

/**
 * One profile image (private or public) for a signed-up account: choose a photo, crop it to a
 * square on this device (the circle shows what avatars show; only the square is uploaded), check
 * and save it once, then reposition, change or remove it. Rejections are shown inline under the
 * picker; the private photo carries the note on how it's protected.
 */
export default function ProfileImagePicker({ kind, state, onChoose, onSave, onRemove, onReposition, onCancel, intro = false }: Props) {
  useLanguage();
  const id = useId();
  const [guidelines, setGuidelines] = useState(false);
  const copy = COPY(kind);
  const [strokes, setStrokes] = useState<InkStroke[]>([]);
  const [point, setPoint] = useState<CropPoint>(state.step === "cropping" ? state.point : CENTER);
  useEffect(() => {
    if (state.step === "cropping") { setPoint(state.point); setStrokes([]); }
  }, [state.step === "cropping" ? state.preview : ""]);
  const chosen = "preview" in state ? state.preview : undefined;
  // A 96 px circle: the medium size of a saved picture (docs/specs/profile-images.md "Sizes").
  const medium = useAvatarSrc(chosen ? { id: "me", name: "", avatar: chosen } : undefined, "medium");
  const preview = chosen ? medium || chosen : undefined;
  const busy = state.step === "preparing" || state.step === "checking";
  const retry = state.step === "rejected" && !!state.preview && (state.reason === "unavailable" || state.reason === "failed");
  const chooseLabel = state.step === "empty" || state.step === "preparing" ? t("profile.choosePhoto") : state.step === "done" ? t("profile.changePhoto") : t("profile.chooseAnother");
  return (
    <section className={`profile-image-picker ${kind}`} aria-labelledby={`${id}-title`} data-step={state.step} data-component="ProfileImagePicker">
      {state.step === "cropping" ? (
        <ProfileCropEditor key={state.preview} className="pip-crop" src={state.preview} shape="picture" point={point} onChange={setPoint}
          annotation={kind === "public" ? { strokes, onChange: setStrokes } : undefined} label={copy.crop} alt={copy.alt} />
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
          {state.step === "preparing" ? t("profile.preparingPhoto")
            : state.step === "cropping" ? t("profile.cropPictureStatus")
            : state.step === "checking" ? t("profile.checkingPhoto")
            : state.step === "done" ? (state.ai ? t("profile.savedAiForEveryone") : t("profile.saved"))
            : ""}
        </p>
        {state.step === "rejected" ? (
          <p className="pip-error" role="alert" data-component="ProfileImagePicker">
            {REJECTION_TEXT[state.reason]}
            {state.reason === "guidelines" ? (
              <> <button type="button" className="pip-link" onClick={() => setGuidelines(true)} data-component="ProfileImagePicker">{t("profile.guidelinesLink")}</button></>
            ) : null}
          </p>
        ) : null}
        <div className="pip-actions" data-component="ProfileImagePicker">
          {state.step === "cropping" ? (
            <>
              <button type="button" className="button primary" onClick={() => onSave(point, strokes)} data-component="ProfileImagePicker">{state.fresh ? t("profile.useThisPhoto") : t("profile.savePosition")}</button>
              {onCancel ? <button type="button" className="button outline" onClick={onCancel} data-component="ProfileImagePicker">{t("common.cancel")}</button> : null}
            </>
          ) : null}
          {retry ? (
            <button type="button" className="button primary" onClick={() => onSave()} data-component="ProfileImagePicker">{t("profile.tryAgain")}</button>
          ) : null}
          {state.step === "done" && onReposition ? (
            <button type="button" className="button outline" onClick={onReposition} aria-label={copy.reposition} data-component="ProfileImagePicker">{t("profile.reposition")}</button>
          ) : null}
          {state.step !== "cropping" ? <ImageUpload component="ProfileImagePicker" className={["button", state.step === "empty" ? "primary" : "outline", "pip-choose", busy ? "disabled" : ""].filter(Boolean).join(" ")} label={copy.choose} disabled={busy} onChoose={onChoose}>{chooseLabel}</ImageUpload> : null}
          {state.step === "rejected" && onCancel ? (
            <button type="button" className="button outline" onClick={onCancel} data-component="ProfileImagePicker">{t("common.cancel")}</button>
          ) : null}
          {state.step === "done" && kind !== "private" ? (
            <button type="button" className="button outline" onClick={onRemove} aria-label={copy.remove} data-component="ProfileImagePicker">{t("common.remove")}</button>
          ) : null}
        </div>
        <p className="pip-note" data-component="ProfileImagePicker">
          {copy.note}
        </p>
      </div>
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </section>
  );
}
