import type { InkStroke } from "#lib/drawing";
import { useEffect, useId, useState } from "react";
import { LegalDialog } from "#lib/legal/LegalDocument";
import ImageUpload from "./ImageUpload";
import { BACKGROUND_REJECTION_TEXT, type BackgroundKind, type BackgroundPickerState, type CropPoint } from "#lib/profile-backgrounds";
import { AiLabel } from "./MediaBadges";
import BackgroundImage from "./BackgroundImage";
import ProfileCropEditor from "./ProfileCropEditor";
import { t, useLanguage } from "#lib/i18n";
import "./ProfileBackgroundPicker.css";

interface Props {
  kind: BackgroundKind;
  state: BackgroundPickerState;
  onChoose: (file: File) => void;
  /** Prepare the crop (only those pixels), check and save it. */
  onSave: (point: CropPoint, strokes?: InkStroke[]) => void;
  onReposition: () => void;
  onRemove: () => void;
  /** Back to the saved background (cancel cropping, dismiss a rejection). */
  onCancel: () => void;
  /** The compact slot of the own-profile sheet: no title or note. */
  compact?: boolean;
}

/** The wording of one background kind (translated when called). */
export const BACKGROUND_COPY = (kind: BackgroundKind) => kind === "private"
  ? { title: t("profile.backgroundTitlePrivate"), audience: t("profile.audiencePrivate"), note: t("profile.backgroundNotePrivate"),
    alt: t("profile.backgroundAltPrivate"), crop: t("profile.cropPrivateBackground"), choose: t("profile.a11yChoosePrivateBackground"),
    reposition: t("profile.a11yRepositionPrivateBackground"), remove: t("profile.a11yRemovePrivateBackground") }
  : { title: t("profile.backgroundTitlePublic"), audience: t("profile.audiencePublic"), note: t("profile.photoNotePublic"),
    alt: t("profile.backgroundAltPublic"), crop: t("profile.cropPublicBackground"), choose: t("profile.a11yChoosePublicBackground"),
    reposition: t("profile.a11yRepositionPublicBackground"), remove: t("profile.a11yRemovePublicBackground") };

/**
 * One profile background (private or public) for a signed-up account: choose a picture, crop it
 * to the profile header's shape on this device (only the crop is uploaded), check and save it
 * once; later reposition (crop the saved picture again), change or remove it. People cards show
 * the middle of the header crop. Rejections show inline.
 */
export default function ProfileBackgroundPicker({ kind, state, onChoose, onSave, onReposition, onRemove, onCancel, compact = false }: Props) {
  useLanguage();
  const id = useId();
  const copy = BACKGROUND_COPY(kind);
  const [guidelines, setGuidelines] = useState(false);
  // The crop being edited (cropping and while checking).
  const [strokes, setStrokes] = useState<InkStroke[]>([]);
  const [point, setPoint] = useState<CropPoint | null>("point" in state && state.point ? state.point : null);
  useEffect(() => {
    if (state.step === "cropping") { setPoint(state.point); setStrokes([]); }
  }, [state.step === "cropping" ? state.preview : "", state.step]);
  const busy = state.step === "preparing" || state.step === "checking";
  const editing = state.step === "cropping" || state.step === "checking" || (state.step === "rejected" && !!state.preview && !!state.point);
  const preview = "preview" in state ? state.preview : undefined;
  const chooseLabel = state.step === "empty" || state.step === "preparing" ? (compact ? t("profile.addShort") : t("profile.choosePicture")) : state.step === "done" ? (compact ? t("profile.replace") : t("profile.changePicture")) : t("profile.chooseAnother");
  const fresh = state.step === "cropping" ? state.fresh : true;
  return (
    <section className={["profile-background-picker", kind, compact ? "compact" : ""].filter(Boolean).join(" ")} aria-labelledby={`${id}-title`} data-step={state.step} data-component="ProfileBackgroundPicker">
      <h3 id={`${id}-title`} className={compact ? "pbp-audience" : ""} data-component="ProfileBackgroundPicker">{compact ? copy.audience : copy.title}</h3>
      {editing && preview && point ? (
        <ProfileCropEditor key={preview} src={preview} shape="header" point={point} onChange={setPoint} disabled={busy || state.step === "rejected"}
          annotation={{ strokes, onChange: setStrokes }} label={copy.crop} alt={copy.alt} />
      ) : (
        <div className="pbp-preview" data-component="ProfileBackgroundPicker">
          {state.step === "done" ? (
            <span role="img" aria-label={copy.alt} className="pbp-image" data-component="ProfileBackgroundPicker">
              <BackgroundImage src={state.preview} crop={state.crop.header} />
              {state.ai ? <AiLabel compact className="pbp-ai" /> : null}
            </span>
          ) : (
            <span className="pbp-empty" data-component="ProfileBackgroundPicker">{state.step === "preparing" ? "" : t("profile.noBackground")}</span>
          )}
        </div>
      )}
      <p className="pbp-status" role="status" data-component="ProfileBackgroundPicker">
        {state.step === "preparing" ? t("profile.preparingPicture")
          : state.step === "checking" ? t("profile.checkingPicture")
          : state.step === "cropping" ? t("profile.cropBackgroundStatus")
          : state.step === "done" ? (state.ai ? t("profile.savedAiLabelled") : t("profile.saved"))
          : ""}
      </p>
      {state.step === "rejected" ? (
        <p className="pbp-error" role="alert" data-component="ProfileBackgroundPicker">
          {BACKGROUND_REJECTION_TEXT[state.reason]}
          {state.reason === "guidelines" ? (
            <> <button type="button" className="pbp-link" onClick={() => setGuidelines(true)} data-component="ProfileBackgroundPicker">{t("profile.guidelinesLink")}</button></>
          ) : null}
        </p>
      ) : null}
      <div className="pbp-actions" data-component="ProfileBackgroundPicker">
        {state.step === "cropping" && point ? (
          <>
            <button type="button" className="button primary" onClick={() => onSave(point, strokes)} data-component="ProfileBackgroundPicker">{fresh ? t("profile.useThisPicture") : t("profile.savePosition")}</button>
            <button type="button" className="button outline" onClick={onCancel} data-component="ProfileBackgroundPicker">{t("common.cancel")}</button>
          </>
        ) : null}
        {state.step === "rejected" && preview && point && (state.reason === "unavailable" || state.reason === "failed") ? (
          <button type="button" className="button primary" onClick={() => onSave(point, strokes)} data-component="ProfileBackgroundPicker">{t("profile.tryAgain")}</button>
        ) : null}
        {state.step !== "cropping" ? (
          <ImageUpload component="ProfileBackgroundPicker" className={["button", state.step === "empty" ? "primary" : "outline", "pbp-choose", busy ? "disabled" : ""].filter(Boolean).join(" ")} label={copy.choose} disabled={busy} onChoose={onChoose}>{chooseLabel}</ImageUpload>
        ) : null}
        {state.step === "done" ? (
          <>
            <button type="button" className="button outline" onClick={onReposition} aria-label={copy.reposition} data-component="ProfileBackgroundPicker">{t("profile.reposition")}</button>
            <button type="button" className="button outline" onClick={onRemove} aria-label={copy.remove} data-component="ProfileBackgroundPicker">{t("common.remove")}</button>
          </>
        ) : null}
        {state.step === "rejected" ? (
          <button type="button" className="button outline" onClick={onCancel} data-component="ProfileBackgroundPicker">{t("common.cancel")}</button>
        ) : null}
      </div>
      {!compact ? <p className="pbp-note" data-component="ProfileBackgroundPicker">{copy.note}</p> : null}
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </section>
  );
}
