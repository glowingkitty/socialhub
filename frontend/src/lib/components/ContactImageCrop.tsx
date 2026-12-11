import type { InkStroke } from "#lib/drawing";
import { useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { openCropSource, prepareContactImageCrop, type CropSource } from "#lib/demo-post-media";
import { CENTER, type CropShape } from "#lib/profile-crop";
import ProfileCropEditor from "./ProfileCropEditor";
import "./ContactImageCrop.css";
import { t } from "#lib/i18n";

export default function ContactImageCrop({ file, shape, label = t("addContact.cropContactPhoto"), onCancel, onSave }: {
  file: File;
  shape: CropShape;
  label?: string;
  onCancel: () => void;
  onSave: (photo: Blob) => void | Promise<void>;
}) {
  const [source, setSource] = useState<CropSource>();
  const [strokes, setStrokes] = useState<InkStroke[]>([]);
  const [point, setPoint] = useState(CENTER);
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const active = useRef(false);
  useEffect(() => {
    let current = true;
    active.current = true;
    let opened: CropSource | undefined;
    void openCropSource(file).then((prepared) => {
      if (!current) { prepared.dispose(); return; }
      opened = prepared;
      setSource(prepared);
    }, (failure: Error) => { if (current) setError(failure.message); });
    return () => { current = false; active.current = false; opened?.dispose(); };
  }, [file]);

  async function save() {
    if (!source || saving) return;
    setSaving(true);
    setError("");
    try {
      const photo = await prepareContactImageCrop(source, shape, point, strokes);
      if (active.current) await onSave(photo);
    } catch {
      if (active.current) setError(t("addContact.pictureSaveFailed"));
    } finally {
      if (active.current) setSaving(false);
    }
  }

  return <Modal aria-label={t("addContact.cropPhoto")} className="contact-image-crop" onClose={() => { if (!saving) onCancel(); }}>
    <h2>{t("addContact.cropPhoto")}</h2>
    {source ? <ProfileCropEditor src={source.preview} shape={shape} point={point} onChange={setPoint}
      annotation={{ strokes, onChange: setStrokes }} disabled={saving} label={label} alt={t("addContact.selectedPhoto")} /> : error ? null : <p role="status">{t("addContact.preparingPhoto")}</p>}
    {error ? <p role="alert">{error}</p> : null}
    <div className="contact-image-crop-actions">
      <button type="button" className="button outline" onClick={onCancel} disabled={saving}>{t("common.cancel")}</button>
      <button type="button" className="button primary" onClick={() => void save()} disabled={!source || saving}>{t("addContact.useThisPhoto")}</button>
    </div>
  </Modal>;
}
