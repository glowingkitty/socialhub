import type { InkStroke } from "#lib/drawing";
import { backend } from "#lib/backend";
import { useStore } from "#lib/store";
import ProfileZoomImage from "./ProfileZoomImage";
import { useEffect, useId, useRef, useState, type TouchEvent } from "react";
import ImageUpload from "./ImageUpload";
import { REJECTION_TEXT, useProfileImagePicker, type ProfileImageKind } from "#lib/profile-images";
import { useBackgroundPicker, type BackgroundKind } from "#lib/profile-backgrounds";
import PersonIcon from "./PersonIcon";
import Modal from "#lib/Modal";
import ProfileBackgroundPicker from "./ProfileBackgroundPicker";
import AvatarViewer, { ViewerAiLabel } from "./AvatarViewer";
import { useAvatarSrc } from "#lib/use-avatar-src";
import { CENTER, HEADER_ASPECT, PICTURE_ASPECT, type CropPoint } from "#lib/profile-crop";
import { useCroppedImage } from "#lib/use-cropped-image";
import ProfileCropEditor from "./ProfileCropEditor";
import { t } from "#lib/i18n";
import "./ProfileMediaSheet.css";

export type ProfileMediaKind = "picture" | "background";

const audienceLine = (kind: ProfileImageKind) => kind === "private" ? t("profile.audiencePrivate") : t("profile.audiencePublic");

/** Full-screen profile media, with a separate viewer for each audience. */
export default function ProfileMediaSheet({ kind, origin, onClose }: {
  kind: ProfileMediaKind; name?: string; origin?: HTMLElement | null; onClose: () => void;
}) {
  useStore();
  const titleId = useId();
  const title = kind === "picture" ? t("profile.mediaPictures") : t("profile.mediaBackgrounds");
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
  // "AI generated" top right (the post viewer's label): the public picture or either background.
  // The private picture is never AI generated (the server refuses it).
  const ai = kind === "picture"
    ? audience === "public" && !!backend().profileImages?.current("public")?.ai
    : !!ownBackground?.ai;
  const heading = (close: () => void) => (
    <>
        <h2 id={titleId}>{title}</h2>
        {ai ? <ViewerAiLabel /> : null}
        <button type="button" className="button outline" onClick={close}>{t("common.close")}</button>
    </>
  );
  const tabs = (
    <div className="profile-media-tabs" role="group" aria-label={t("profile.a11yPictureAudience")}>
        {(["private", "public"] as const).map((value) =>
          <button key={value} type="button" className="button outline" aria-pressed={audience === value}
            onClick={() => setAudience(value)}>{value === "private" ? t("profile.audiencePrivateShort") : t("profile.audiencePublicShort")}</button>)}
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
      {ownBackground ? <button className="button outline" onClick={() => setEditingBackground(false)}>{t("profile.viewFullBackground")}</button> : null}
    </Modal>
  );
  return (
    <AvatarViewer aria-labelledby={titleId} onClose={onClose}
      header={(close) => <><div className="av-heading">{heading(close)}</div>{tabs}</>}>
      {fullBackground ? <ProfileZoomImage key={fullBackground} src={fullBackground} alt={t("profile.backgroundAltOwn")} /> : <span data-avatar-pending hidden />}
      <div className="av-bottom av-chrome">
        <button type="button" className="button outline" onClick={() => setEditingBackground(true)}>{t("profile.editBackground")}</button>
      </div>
    </AvatarViewer>
  );
}

function BackgroundSlot({ kind }: { kind: BackgroundKind }) {
  const picker = useBackgroundPicker(kind);
  return (
    <ProfileBackgroundPicker compact kind={kind} state={picker.state}
      onChoose={(file) => void picker.choose(file)} onSave={(point, strokes) => void picker.save(point, strokes)}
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
  const [strokes, setStrokes] = useState<InkStroke[]>([]);
  const [point, setPoint] = useState<CropPoint>(CENTER);
  const cropping = state.step === "cropping" ? state : null;
  useEffect(() => {
    if (cropping) { setPoint(cropping.point); setStrokes([]); }
  }, [cropping?.preview]);
  const busy = state.step === "preparing" || state.step === "checking";
  const alt = kind === "private" ? t("profile.photoAltPrivate") : t("profile.photoAltPublic");
  return (
    <section aria-labelledby={`${id}-title`} data-step={state.step} data-component="ProfileMediaSheet">
        {cropping ? (
          <ProfileCropEditor key={cropping.preview} className="av-crop" src={cropping.preview} shape="picture" point={point} onChange={setPoint}
            annotation={kind === "public" ? { strokes, onChange: setStrokes } : undefined} label={kind === "private" ? t("profile.cropPrivatePhoto") : t("profile.cropPublicPhoto")} alt={alt} />
        ) : preview ? (
          <ProfileZoomImage key={preview} src={preview} alt={alt} />
        ) : chosen ? <span data-avatar-pending hidden /> : (
          <span className="av-empty" aria-hidden="true" data-component="ProfileMediaSheet"><PersonIcon /></span>
        )}
      <div className="av-bottom av-chrome">
      <p id={`${id}-title`} data-component="ProfileMediaSheet">{audienceLine(kind)}</p>
      <p className="pms-status" role="status" data-component="ProfileMediaSheet">
        {state.step === "preparing" ? t("profile.preparingPhoto") : state.step === "cropping" ? t("profile.cropPictureStatus") : state.step === "checking" ? t("profile.checkingPhoto") : state.step === "done" ? (state.ai ? t("profile.savedAiShort") : t("profile.saved")) : ""}
      </p>
      {state.step === "rejected" ? <p className="pms-error" role="alert" data-component="ProfileMediaSheet">{REJECTION_TEXT[state.reason]}</p> : null}
      <div className="pms-actions" data-component="ProfileMediaSheet">
        {cropping ? (
          <>
            <button type="button" className="button primary" onClick={() => void picker.save(point, strokes)} data-component="ProfileMediaSheet">{cropping.fresh ? t("profile.useThisPhoto") : t("profile.savePosition")}</button>
            <button type="button" className="button outline" onClick={picker.reset} data-component="ProfileMediaSheet">{t("common.cancel")}</button>
          </>
        ) : (
          <ImageUpload component="ProfileMediaSheet" className={["button", state.step === "empty" ? "primary" : "outline", busy ? "disabled" : ""].filter(Boolean).join(" ")} label={kind === "private" ? t("profile.a11yChoosePrivatePhoto") : t("profile.a11yChoosePublicPhoto")} disabled={busy} onChoose={(file) => void picker.choose(file)}>{state.step === "done" ? t("profile.replace") : state.step === "rejected" ? t("profile.chooseAnother") : t("profile.addShort")}</ImageUpload>
        )}
        {state.step === "done" ? (
          <>
            <button type="button" className="button outline" onClick={() => void picker.reposition()} aria-label={kind === "private" ? t("profile.a11yRepositionPrivatePhoto") : t("profile.a11yRepositionPublicPhoto")} data-component="ProfileMediaSheet">{t("profile.reposition")}</button>
            <button type="button" className="button outline" onClick={() => void picker.remove()} aria-label={kind === "private" ? t("profile.a11yRemovePrivatePhoto") : t("profile.a11yRemovePublicPhoto")} data-component="ProfileMediaSheet">{t("common.remove")}</button>
          </>
        ) : null}
        {state.step === "rejected" && picker.canRetry && (state.reason === "unavailable" || state.reason === "failed") ? (
          <button type="button" className="button primary" onClick={() => void picker.save()} data-component="ProfileMediaSheet">{t("profile.tryAgain")}</button>
        ) : null}
        {state.step === "rejected" ? <button type="button" className="button outline" onClick={picker.reset} data-component="ProfileMediaSheet">{t("common.cancel")}</button> : null}
      </div>
      </div>
    </section>
  );
}
