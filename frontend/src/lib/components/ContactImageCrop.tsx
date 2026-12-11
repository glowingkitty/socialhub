import type { InkStroke } from "#lib/drawing";
import { useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { openCropSource, prepareContactImageCrop, type CropSource } from "#lib/demo-post-media";
import { CENTER, type CropShape } from "#lib/profile-crop";
import ProfileCropEditor from "./ProfileCropEditor";
import "./ContactImageCrop.css";

export default function ContactImageCrop({ file, shape, label = "Crop contact photo", onCancel, onSave }: {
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
      if (active.current) setError("Couldn’t save the picture. Try again.");
    } finally {
      if (active.current) setSaving(false);
    }
  }

  return <Modal aria-label="Crop photo" className="contact-image-crop" onClose={() => { if (!saving) onCancel(); }}>
    <h2>Crop photo</h2>
    {source ? <ProfileCropEditor src={source.preview} shape={shape} point={point} onChange={setPoint}
      annotation={{ strokes, onChange: setStrokes }} disabled={saving} label={label} alt="Selected photo" /> : error ? null : <p role="status">Preparing photo…</p>}
    {error ? <p role="alert">{error}</p> : null}
    <div className="contact-image-crop-actions">
      <button type="button" className="button outline" onClick={onCancel} disabled={saving}>Cancel</button>
      <button type="button" className="button primary" onClick={() => void save()} disabled={!source || saving}>Use this photo</button>
    </div>
  </Modal>;
}
