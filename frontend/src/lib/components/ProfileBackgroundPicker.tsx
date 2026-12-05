import { useEffect, useId, useState, type ChangeEvent } from "react";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { PROFILE_PHOTO_ACCEPT } from "#lib/demo-post-media";
import { BACKGROUND_REJECTION_TEXT, type BackgroundKind, type BackgroundPickerState, type CropPoint } from "#lib/profile-backgrounds";
import { AiLabel } from "./MediaBadges";
import BackgroundImage from "./BackgroundImage";
import ProfileCropEditor from "./ProfileCropEditor";
import "./ProfileBackgroundPicker.css";

interface Props {
  kind: BackgroundKind;
  state: BackgroundPickerState;
  onChoose: (file: File) => void;
  /** Prepare the crop (only those pixels), check and save it. */
  onSave: (point: CropPoint) => void;
  onReposition: () => void;
  onRemove: () => void;
  /** Back to the saved background (cancel cropping, dismiss a rejection). */
  onCancel: () => void;
  /** The compact slot of the own-profile sheet: no title or note. */
  compact?: boolean;
}

export const BACKGROUND_COPY: Record<BackgroundKind, { title: string; audience: string; note: string; alt: string }> = {
  private: {
    title: "Private background",
    audience: "Private · seen by people you’ve met",
    note: "Checked once when you upload it, then end-to-end encrypted. Only people you’ve met can see it.",
    alt: "Your private background",
  },
  public: {
    title: "Public background",
    audience: "Public · seen by everyone",
    note: "Checked once when you upload it. Anyone can see it.",
    alt: "Your public background",
  },
};

/**
 * One profile background (private or public) for a signed-up account: choose a picture, crop it
 * to the profile header's shape on this device (only the crop is uploaded), check and save it
 * once; later reposition (crop the saved picture again), change or remove it. People cards show
 * the middle of the header crop. Rejections show inline.
 */
export default function ProfileBackgroundPicker({ kind, state, onChoose, onSave, onReposition, onRemove, onCancel, compact = false }: Props) {
  const id = useId();
  const copy = BACKGROUND_COPY[kind];
  const [guidelines, setGuidelines] = useState(false);
  // The crop being edited (cropping and while checking).
  const [point, setPoint] = useState<CropPoint | null>("point" in state && state.point ? state.point : null);
  useEffect(() => {
    if (state.step === "cropping") setPoint(state.point);
  }, [state.step === "cropping" ? state.preview : "", state.step]);
  const busy = state.step === "preparing" || state.step === "checking";
  const editing = state.step === "cropping" || state.step === "checking" || (state.step === "rejected" && !!state.preview && !!state.point);
  const preview = "preview" in state ? state.preview : undefined;
  function picked(event: ChangeEvent<HTMLInputElement>) {
    const file = event.currentTarget.files?.[0];
    event.currentTarget.value = "";
    if (file) onChoose(file);
  }
  const chooseLabel = state.step === "empty" || state.step === "preparing" ? (compact ? "Add" : "Choose a picture") : state.step === "done" ? (compact ? "Replace" : "Change picture") : "Choose another";
  const fresh = state.step === "cropping" ? state.fresh : true;
  return (
    <section className={["profile-background-picker", kind, compact ? "compact" : ""].filter(Boolean).join(" ")} aria-labelledby={`${id}-title`} data-step={state.step} data-component="ProfileBackgroundPicker">
      <h3 id={`${id}-title`} className={compact ? "pbp-audience" : ""} data-component="ProfileBackgroundPicker">{compact ? copy.audience : copy.title}</h3>
      {editing && preview && point ? (
        <ProfileCropEditor key={preview} src={preview} shape="header" point={point} onChange={setPoint} disabled={busy || state.step === "rejected"}
          label={`Crop your ${kind} background`} alt={copy.alt} />
      ) : (
        <div className="pbp-preview" data-component="ProfileBackgroundPicker">
          {state.step === "done" ? (
            <span role="img" aria-label={copy.alt} className="pbp-image" data-component="ProfileBackgroundPicker">
              <BackgroundImage src={state.preview} crop={state.crop.header} />
              {state.ai ? <AiLabel compact className="pbp-ai" /> : null}
            </span>
          ) : (
            <span className="pbp-empty" data-component="ProfileBackgroundPicker">{state.step === "preparing" ? "" : "No background"}</span>
          )}
        </div>
      )}
      <p className="pbp-status" role="status" data-component="ProfileBackgroundPicker">
        {state.step === "preparing" ? "Preparing your picture…"
          : state.step === "checking" ? "Checking your picture…"
          : state.step === "cropping" ? "Drag and zoom to choose your profile header. Only the part in the frame is uploaded; People cards show its middle."
          : state.step === "done" ? (state.ai ? "Saved. It’s labelled “AI generated”." : "Saved.")
          : ""}
      </p>
      {state.step === "rejected" ? (
        <p className="pbp-error" role="alert" data-component="ProfileBackgroundPicker">
          {BACKGROUND_REJECTION_TEXT[state.reason]}
          {state.reason === "guidelines" ? (
            <> <button type="button" className="pbp-link" onClick={() => setGuidelines(true)} data-component="ProfileBackgroundPicker">Read the community guidelines</button></>
          ) : null}
        </p>
      ) : null}
      <div className="pbp-actions" data-component="ProfileBackgroundPicker">
        {state.step === "cropping" && point ? (
          <>
            <button type="button" className="button primary" onClick={() => onSave(point)} data-component="ProfileBackgroundPicker">{fresh ? "Use this picture" : "Save position"}</button>
            <button type="button" className="button outline" onClick={onCancel} data-component="ProfileBackgroundPicker">Cancel</button>
          </>
        ) : null}
        {state.step === "rejected" && preview && point && (state.reason === "unavailable" || state.reason === "failed") ? (
          <button type="button" className="button primary" onClick={() => onSave(point)} data-component="ProfileBackgroundPicker">Try again</button>
        ) : null}
        {state.step !== "cropping" ? (
          <label className={["button", state.step === "empty" ? "primary" : "outline", "pbp-choose", busy ? "disabled" : ""].filter(Boolean).join(" ")} data-component="ProfileBackgroundPicker">
            <span aria-hidden="true">{chooseLabel}</span>
            <input type="file" accept={PROFILE_PHOTO_ACCEPT} className="sr-only" disabled={busy}
              aria-label={`Choose a ${kind} background`} onChange={picked} />
          </label>
        ) : null}
        {state.step === "done" ? (
          <>
            <button type="button" className="button outline" onClick={onReposition} aria-label={`Reposition ${copy.title.toLowerCase()}`} data-component="ProfileBackgroundPicker">Reposition</button>
            <button type="button" className="button outline" onClick={onRemove} aria-label={`Remove ${copy.title.toLowerCase()}`} data-component="ProfileBackgroundPicker">Remove</button>
          </>
        ) : null}
        {state.step === "rejected" ? (
          <button type="button" className="button outline" onClick={onCancel} data-component="ProfileBackgroundPicker">Cancel</button>
        ) : null}
      </div>
      {!compact ? <p className="pbp-note" data-component="ProfileBackgroundPicker">{copy.note}</p> : null}
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </section>
  );
}
