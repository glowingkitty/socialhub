import { useState } from "react";
import { backend } from "#lib/backend";
import { draftFromContact } from "#lib/demo";
import { friendlyError } from "#lib/backend/errors";
import ProfileZoomImage from "./ProfileZoomImage";
import { photoUrl } from "#lib/photo-store";
import type { SavedContact } from "#lib/types";
import { useStore } from "#lib/store";
import type { ProfileMediaKind } from "./ProfileMediaSheet";
import ContactImageCrop from "./ContactImageCrop";
import ImageUpload from "./ImageUpload";
import AvatarViewer from "./AvatarViewer";
import "./ProfileMediaSheet.css";
import { t } from "#lib/i18n";

export default function ContactMediaViewer({ contact, kind, mainPhoto, origin, onClose }: {
  contact: SavedContact;
  kind: ProfileMediaKind;
  mainPhoto?: string;
  origin?: HTMLElement | null;
  onClose: () => void;
}) {
  useStore();
  const [file, setFile] = useState<File>();
  const [saved, setSaved] = useState(!mainPhoto);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const id = kind === "picture" ? contact.photoId : contact.backgroundId;
  const title = kind === "picture" ? t("addContact.mediaPicture") : t("addContact.mediaBackground");
  const image = saved ? photoUrl(id) : mainPhoto;

  async function save(photo?: Blob) {
    setBusy(true);
    setError("");
    try {
      if (kind === "background") await backend().contacts.setBackground(contact.id, photo);
      else await backend().contacts.save({ ...draftFromContact(contact), photo, photoId: undefined }, contact.id);
    } catch (failure) {
      if (photo) throw failure;
      setError(friendlyError(failure, t("addContact.mediaSaveFailed")));
    } finally {
      setBusy(false);
    }
  }

  const heading = (close: () => void) => (
    <>
        <h2>{title}</h2>
        <button type="button" className="button outline" onClick={close}>{t("common.close")}</button>
    </>
  );
  const tabs = mainPhoto ? <div className="profile-media-tabs" role="group" aria-label={t("addContact.a11yMediaTabs")}>
        <button type="button" className="button outline" aria-pressed={!saved} onClick={() => setSaved(false)}>{t("addContact.mediaTheirPhoto")}</button>
        <button type="button" className="button outline" aria-pressed={saved} onClick={() => setSaved(true)}>{t("addContact.mediaSavedPhoto")}</button>
      </div> : null;
  const tools = <>
      {error ? <p role="alert">{error}</p> : null}
      {saved ? <div className="profile-media-tabs">
        <ImageUpload label={id ? t("addContact.mediaReplacePicture") : t("addContact.mediaAddPicture")} disabled={busy} onChoose={setFile}>
          {id ? t("addContact.mediaReplace") : t("addContact.mediaAddPicture")}
        </ImageUpload>
        {id ? <button type="button" className="button outline" disabled={busy} onClick={() => void save()}>{t("common.remove")}</button> : null}
      </div> : null}
  </>;
  return (
    <AvatarViewer origin={kind === "picture" ? origin : null} aria-label={title} onClose={onClose}
      header={(close) => <><div className="av-heading">{heading(close)}</div>{tabs}</>}>
      {image ? <ProfileZoomImage key={image} src={image} alt={title} /> : <p className="av-empty">{kind === "picture" ? t("addContact.mediaNoPicture") : t("addContact.mediaNoBackground")}</p>}
      {file ? <ContactImageCrop file={file} shape={kind === "picture" ? "picture" : "header"} onCancel={() => setFile(undefined)}
        onSave={async (photo) => { await save(photo); setFile(undefined); }} /> : null}
      {saved || error ? <div className="av-bottom av-chrome">{tools}</div> : null}
    </AvatarViewer>
  );
}
