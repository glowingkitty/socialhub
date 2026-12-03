import { useState, type ChangeEvent } from "react";
import { backend } from "#lib/backend";
import { draftFromContact } from "#lib/demo";
import { friendlyError } from "#lib/backend/errors";
import Modal from "#lib/Modal";
import { photoUrl, preparePhoto } from "#lib/photo-store";
import type { SavedContact } from "#lib/types";
import { useStore } from "#lib/store";
import type { ProfileMediaKind } from "./ProfileMediaSheet";
import AvatarViewer from "./AvatarViewer";
import "./ProfileMediaSheet.css";

export default function ContactMediaViewer({ contact, kind, mainPhoto, origin, onClose }: {
  contact: SavedContact;
  kind: ProfileMediaKind;
  mainPhoto?: string;
  origin?: HTMLElement | null;
  onClose: () => void;
}) {
  useStore();
  const [saved, setSaved] = useState(!mainPhoto);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const id = kind === "picture" ? contact.photoId : contact.backgroundId;
  const title = kind === "picture" ? "Profile picture" : "Background";
  const image = saved ? photoUrl(id) : mainPhoto;

  async function save(file?: File) {
    setBusy(true);
    setError("");
    try {
      const photo = file ? await preparePhoto(file) : undefined;
      if (kind === "background") await backend().contacts.setBackground(contact.id, photo);
      else await backend().contacts.save({ ...draftFromContact(contact), photo, photoId: undefined }, contact.id);
    } catch (failure) {
      setError(friendlyError(failure, "Couldn’t save the picture. Choose a supported image and try again."));
    } finally {
      setBusy(false);
    }
  }

  function picked(event: ChangeEvent<HTMLInputElement>) {
    const file = event.currentTarget.files?.[0];
    event.currentTarget.value = "";
    if (file) void save(file);
  }

  const heading = (close: () => void) => (
    <>
        <h2>{title}</h2>
        <button type="button" className="button outline" onClick={close}>Close</button>
    </>
  );
  const tabs = mainPhoto ? <div className="profile-media-tabs" role="group" aria-label="Profile pictures">
        <button type="button" className="button outline" aria-pressed={!saved} onClick={() => setSaved(false)}>Profile photo</button>
        <button type="button" className="button outline" aria-pressed={saved} onClick={() => setSaved(true)}>Your saved photo</button>
      </div> : null;
  const tools = <>
      {error ? <p role="alert">{error}</p> : null}
      {saved ? <div className="profile-media-tabs">
        <label className="button outline">
          <span>{id ? "Replace" : "Add picture"}</span>
          <input type="file" accept="image/*" className="sr-only" aria-label={id ? "Replace picture" : "Add picture"} disabled={busy} onChange={picked} />
        </label>
        {id ? <button type="button" className="button outline" disabled={busy} onClick={() => void save()}>Remove</button> : null}
      </div> : null}
  </>;
  if (kind === "picture") return (
    <AvatarViewer origin={origin} aria-label={title} onClose={onClose}
      header={(close) => <><div className="av-heading">{heading(close)}</div>{tabs}</>}>
      {image ? <img src={image} alt={title} data-avatar-image /> : <p className="av-empty">No profile picture added yet.</p>}
      {saved || error ? <div className="av-bottom av-chrome">{tools}</div> : null}
    </AvatarViewer>
  );
  return (
    <Modal className="profile-media-viewer" aria-label={title} onClose={onClose}>
      <header>{heading(onClose)}</header>
      <div className="contact-media-frame">
        {image ? <img src={image} alt={title} /> : <p>No background added yet.</p>}
      </div>
      {tools}
    </Modal>
  );
}
