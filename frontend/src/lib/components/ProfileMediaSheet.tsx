import { backend } from "#lib/backend";
import { useStore } from "#lib/store";
import ProfileZoomImage from "./ProfileZoomImage";
import { useEffect, useId, useRef, useState, type ChangeEvent, type TouchEvent } from "react";
import { PROFILE_PHOTO_ACCEPT } from "#lib/demo-post-media";
import { LEGACY_PICTURE_TEXT, REJECTION_TEXT, useProfileImagePicker, type ProfileImageKind } from "#lib/profile-images";
import { useBackgroundPicker, type BackgroundKind } from "#lib/profile-backgrounds";
import { AiLabel } from "./MediaBadges";
import PersonIcon from "./PersonIcon";
import Modal from "#lib/Modal";
import ProfileBackgroundPicker from "./ProfileBackgroundPicker";
import AvatarViewer from "./AvatarViewer";
import { useAvatarSrc } from "#lib/use-avatar-src";
import { ownPictureLegacy } from "#lib/profile-picture-sizes";
import { CENTER, HEADER_ASPECT, PICTURE_ASPECT, type CropPoint } from "#lib/profile-crop";
import { useCroppedImage } from "#lib/use-cropped-image";
import ProfileCropEditor from "./ProfileCropEditor";
import "./ProfileMediaSheet.css";

export type ProfileMediaKind = "picture" | "background";

const AUDIENCE: Record<ProfileImageKind, string> = {
  private: "Private · seen by people you’ve met",
  public: "Public · seen by everyone",
};

/** Full-screen profile media, with a separate viewer for each audience. */
export default function ProfileMediaSheet({ kind, origin, onClose }: {
  kind: ProfileMediaKind; name?: string; origin?: HTMLElement | null; onClose: () => void;
}) {
  useStore();
  const titleId = useId();
  const title = kind === "picture" ? "Profile pictures" : "Backgrounds";
  const [audience, setAudience] = useState<ProfileImageKind>("private");
  const [editingBackground, setEditingBackground] = useState(false);
  const ownBackground = kind === "background" ? backend().profileBackgrounds?.current(audience) : undefined;
  // Full screen shows the header's crop in high resolution (older backgrounds: cut from the whole picture).
  const fullBackground = useCroppedImage(ownBackground?.header, HEADER_ASPECT, ownBackground?.crop.header ?? CENTER);
  const touch = useRef<{ x: number; y: number } | null>(null);
  const startSwipe = (event: TouchEvent) => {
    if (event.touches.length === 1 && !(event.target as Element).closest("button,input,.background-crop-editor,.profile-zoom-stage[data-zoom]:not([data-zoom='1'])"))
      touch.current = { x: event.touches[0].clientX, y: event.touches[0].clientY };
    else touch.current = null;
  };
  const endSwipe = (event: TouchEvent) => {
    const start = touch.current;
    touch.current = null;
    if (!start) return;
    const { clientX, clientY } = event.changedTouches[0];
    const distance = clientX - start.x;
    if (Math.abs(distance) > 60 && Math.abs(clientY - start.y) < 40) setAudience(distance < 0 ? "public" : "private");
  };
  const heading = (close: () => void) => (
    <>
        <h2 id={titleId}>{title}</h2>
        <button type="button" className="button outline" onClick={close}>Close</button>
    </>
  );
  const tabs = (
    <div className="profile-media-tabs" role="group" aria-label="Picture audience">
        {(["private", "public"] as const).map((value) =>
          <button key={value} type="button" className="button outline" aria-pressed={audience === value}
            onClick={() => setAudience(value)}>{value === "private" ? "Private" : "Public"}</button>)}
    </div>
  );
  if (kind === "picture") return (
    <AvatarViewer origin={origin} aria-labelledby={titleId} onClose={onClose} onTouchStart={startSwipe} onTouchEnd={endSwipe}
      header={(close) => <><div className="av-heading">{heading(close)}</div>{tabs}</>}>
      <PictureSlot key={audience} kind={audience} />
    </AvatarViewer>
  );
  if (editingBackground || !ownBackground) return (
    <Modal className="profile-media-viewer" aria-labelledby={titleId} onClose={onClose} onTouchStart={startSwipe} onTouchEnd={endSwipe}>
      <header>{heading(onClose)}</header>
      {tabs}
      <div className={`profile-media-sheet ${kind}`} data-component="ProfileMediaSheet">
        <BackgroundSlot key={audience} kind={audience} />
      </div>
      {ownBackground ? <button className="button outline" onClick={() => setEditingBackground(false)}>View full background</button> : null}
    </Modal>
  );
  return (
    <AvatarViewer aria-labelledby={titleId} onClose={onClose}
      header={(close) => <><div className="av-heading">{heading(close)}</div>{tabs}</>}>
      {fullBackground ? <ProfileZoomImage key={fullBackground} src={fullBackground} alt="Your profile background" /> : <span data-avatar-pending hidden />}
      <div className="av-bottom av-chrome">
        <button type="button" className="button outline" onClick={() => setEditingBackground(true)}>Edit background</button>
      </div>
    </AvatarViewer>
  );
}

function BackgroundSlot({ kind }: { kind: BackgroundKind }) {
  const picker = useBackgroundPicker(kind);
  return (
    <ProfileBackgroundPicker compact kind={kind} state={picker.state}
      onChoose={(file) => void picker.choose(file)} onSave={(point) => void picker.save(point)}
      onReposition={() => void picker.reposition()} onRemove={() => void picker.remove()} onCancel={picker.reset} />
  );
}

/**
 * One profile picture slot: the picture full screen, audience, Replace/Add, Reposition, Remove.
 * A chosen photo (or Reposition) opens the square crop editor; the crop is checked on "Use this photo".
 */
function PictureSlot({ kind }: { kind: ProfileImageKind }) {
  const id = useId();
  const picker = useProfileImagePicker(kind);
  const { state } = picker;
  const chosen = "preview" in state && state.step !== "cropping" ? state.preview : undefined;
  // Full screen: the saved picture's large size (loaded once; the small one shows meanwhile),
  // as the square the circle shows (older uncropped pictures: their centred square).
  const large = useAvatarSrc(chosen ? { id: "me", name: "", avatar: chosen } : undefined, "large");
  const preview = useCroppedImage(chosen ? large || chosen : undefined, PICTURE_ASPECT, CENTER);
  const [point, setPoint] = useState<CropPoint>(CENTER);
  const cropping = state.step === "cropping" ? state : null;
  useEffect(() => {
    if (cropping) setPoint(cropping.point);
  }, [cropping?.preview]);
  const busy = state.step === "preparing" || state.step === "checking";
  const alt = kind === "private" ? "Your private photo" : "Your public photo";
  function picked(event: ChangeEvent<HTMLInputElement>) {
    const file = event.currentTarget.files?.[0];
    event.currentTarget.value = "";
    if (file) void picker.choose(file);
  }
  return (
    <section aria-labelledby={`${id}-title`} data-step={state.step} data-component="ProfileMediaSheet">
        {cropping ? (
          <ProfileCropEditor key={cropping.preview} className="av-crop" src={cropping.preview} shape="picture" point={point} onChange={setPoint}
            label={`Crop your ${kind} photo`} alt={alt} />
        ) : preview ? (
          <ProfileZoomImage key={preview} src={preview} alt={alt} />
        ) : chosen ? <span data-avatar-pending hidden /> : (
          <span className="av-empty" aria-hidden="true" data-component="ProfileMediaSheet"><PersonIcon /></span>
        )}
      {state.step === "done" && state.ai ? <AiLabel compact className="av-label av-chrome" /> : null}
      <div className="av-bottom av-chrome">
      <p id={`${id}-title`} data-component="ProfileMediaSheet">{AUDIENCE[kind]}</p>
      <p className="pms-status" role="status" data-component="ProfileMediaSheet">
        {state.step === "preparing" ? "Preparing your photo…" : state.step === "cropping" ? "Drag and zoom. Only the square is uploaded; the circle is what your picture shows." : state.step === "checking" ? "Checking your photo…" : state.step === "done" ? (state.ai ? "Saved. Labelled “AI generated”." : "Saved.") : ""}
      </p>
      {state.step === "rejected" ? <p className="pms-error" role="alert" data-component="ProfileMediaSheet">{REJECTION_TEXT[state.reason]}</p> : null}
      {state.step === "done" && ownPictureLegacy(kind) ? <p className="pms-legacy" data-component="ProfileMediaSheet">{LEGACY_PICTURE_TEXT}</p> : null}
      <div className="pms-actions" data-component="ProfileMediaSheet">
        {cropping ? (
          <>
            <button type="button" className="button primary" onClick={() => void picker.save(point)} data-component="ProfileMediaSheet">{cropping.fresh ? "Use this photo" : "Save position"}</button>
            <button type="button" className="button outline" onClick={picker.reset} data-component="ProfileMediaSheet">Cancel</button>
          </>
        ) : (
          <label className={["button", state.step === "empty" ? "primary" : "outline", busy ? "disabled" : ""].filter(Boolean).join(" ")} data-component="ProfileMediaSheet">
            <span aria-hidden="true">{state.step === "done" ? "Replace" : state.step === "rejected" ? "Choose another" : "Add"}</span>
            <input type="file" accept={PROFILE_PHOTO_ACCEPT} className="sr-only" disabled={busy}
              aria-label={kind === "private" ? "Choose a private photo" : "Choose a public photo"} onChange={picked} />
          </label>
        )}
        {state.step === "done" ? (
          <>
            <button type="button" className="button outline" onClick={() => void picker.reposition()} aria-label={`Reposition ${kind} photo`} data-component="ProfileMediaSheet">Reposition</button>
            <button type="button" className="button outline" onClick={() => void picker.remove()} aria-label={`Remove ${kind} photo`} data-component="ProfileMediaSheet">Remove</button>
          </>
        ) : null}
        {state.step === "rejected" && picker.canRetry && (state.reason === "unavailable" || state.reason === "failed") ? (
          <button type="button" className="button primary" onClick={() => void picker.save()} data-component="ProfileMediaSheet">Try again</button>
        ) : null}
        {state.step === "rejected" ? <button type="button" className="button outline" onClick={picker.reset} data-component="ProfileMediaSheet">Cancel</button> : null}
      </div>
      </div>
    </section>
  );
}
