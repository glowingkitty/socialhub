import { UploadIcon } from "./ImageUpload";
import { preparePhotoEdit, sameEdit, type DraftOriginal } from "#lib/composer-photo-edit";
import type { PhotoEdit } from "#lib/photo-edit";
import { rasterAttachment } from "#lib/svg-attachments";
import { EditorIconSvg } from "./PhotoEditorIcons";
import PhotoEditor from "./PhotoEditor";
import { useEffect, useReducer, useRef, useState } from "react";
import { backend } from "#lib/backend";
import { mediaProvenance } from "#lib/backend/media-provenance";
import { REAL_BACKEND } from "#lib/backend/mode";
import type { ItemMedia } from "#lib/backend/types";
import { POST_MEDIA_ACCEPT, isPostVideo, preparePostMedia, type PreparedPostMedia } from "#lib/demo-post-media";
import { t } from "#lib/i18n";
import { postMedia } from "#lib/demo-post-store";
import type { Post } from "#lib/types";

interface Props {
  /** Event (one cover) or project (several). */
  max: number;
  value: ItemMedia[];
  onChange: (media: ItemMedia[]) => void;
  /** The item being edited: its current media show as kept tiles. */
  itemId?: string;
  label: string;
  disabled?: boolean;
  /** Previews never upload. */
  preview?: boolean;
  onBusy?: (busy: boolean) => void;
  /**
   * The project form opens the file picker from its icon row: it calls this (synchronously, in
   * the click) and the field's own add button is left out.
   */
  openRef?: { current: (() => void) | null };
}

function Tile({ media, itemId, onRemove, onEdit, disabled, uploadPhase }: { media: ItemMedia; itemId?: string; onRemove: () => void; onEdit?: () => void; disabled?: boolean; uploadPhase?: string }) {
  const image = useRef<HTMLImageElement>(null);
  useEffect(() => {
    if (!image.current) return;
    if ("keep" in media) {
      const view = itemId ? postMedia({ id: itemId } as Post)[media.keep] : undefined;
      if (view) image.current.src = view.thumbnail;
      return;
    }
    const url = URL.createObjectURL(media.thumbnail);
    image.current.src = url;
    return () => URL.revokeObjectURL(url);
  }, [media, itemId]);
  const video = "keep" in media ? false : media.kind === "video";
  return (
    <li className="item-media-tile" data-upload={uploadPhase} data-component="ItemMediaField">
      <img ref={image} alt={t(video ? "composer.altVideoPreview" : "composer.altPhotoPreview")} />
      {uploadPhase === "uploaded" && <span className="item-tile-done" role="img" aria-label={t(video ? "composer.a11yVideoUploaded" : "composer.a11yPhotoUploaded")}>✓</span>}
      {onEdit && <button type="button" className="item-media-edit" aria-label={t("composer.photoEditTitle")} title={t("composer.photoEditTitle")} disabled={disabled}
        onClick={onEdit}><EditorIconSvg name="draw" size={16} /></button>}
      <button type="button" aria-label={t(video ? "composer.a11yRemoveVideo" : "composer.a11yRemovePhoto")} disabled={disabled} onClick={onRemove}>×</button>
    </li>
  );
}

/**
 * Photos and videos for an event cover or a project: prepared on this device exactly like post
 * media (three photo sizes, videos transcoded with a poster and still frames), then uploaded
 * encrypted in the background (real build) before the item is saved.
 */
export default function ItemMediaField({ max, value, onChange, itemId, label, disabled, preview, onBusy, openRef }: Props) {
  const input = useRef<HTMLInputElement>(null);

  const [editing, setEditing] = useState<PreparedPostMedia>();
  const originals = useRef(new Map<string, DraftOriginal>());
  const [preparing, setPreparing] = useState(0);
  const [error, setError] = useState("");
  const [, rerender] = useReducer((n: number) => n + 1, 0);
  const uploads = REAL_BACKEND && !preview ? backend().posts.uploads : undefined;
  useEffect(() => uploads?.subscribe(rerender), [uploads]);
  useEffect(() => onBusy?.(preparing > 0), [preparing]);
  const latest = useRef(value);
  latest.current = value;
  if (openRef) openRef.current = () => { if (latest.current.length < max && !disabled) input.current?.click(); };

  async function add(files: File[]) {
    setError("");
    const room = max - latest.current.length;
    const chosen = files.slice(0, Math.max(0, room));
    if (files.length > room) setError(max === 1 ? t("composer.oneCover") : t("composer.upToMedia", { max }));
    for (const file of chosen) {
      setPreparing((n) => n + 1);
      try {
        const provenance = uploads ? mediaProvenance(file) : undefined;
        const source = await rasterAttachment(file);
        const prepared: PreparedPostMedia = await preparePostMedia(source);
        prepared.aiProvenance = await provenance;
        if (prepared.kind === "image") originals.current.set(prepared.id, { source, edit: null, kept: true });
        uploads?.add(prepared);
        const next = max === 1 ? [prepared] : [...latest.current, prepared];
        latest.current = next;
        onChange(next);
      } catch (failure) {
        setError(failure instanceof Error && failure.message ? failure.message : t("composer.prepareError"));
      } finally {
        setPreparing((n) => n - 1);
      }
    }
  }

  async function applyEdit(item: PreparedPostMedia, edit: PhotoEdit | null) {
    setEditing(undefined);
    const original = originals.current.get(item.id) ?? { source: item.file, edit: null, kept: false };
    if (sameEdit(edit, original.edit)) return;
    setError("");
    setPreparing((n) => n + 1);
    try {
      const prepared = await preparePhotoEdit(original, edit, item);
      if (!latest.current.some((media) => !("keep" in media) && media.id === item.id)) return;
      const next = latest.current.map((media) => !("keep" in media) && media.id === item.id ? prepared : media);
      originals.current.delete(item.id);
      originals.current.set(prepared.id, { ...original, edit });
      uploads?.discard(item.id);
      uploads?.add(prepared);
      latest.current = next;
      onChange(next);
    } catch (failure) {
      setError(failure instanceof Error ? failure.message : t("composer.applyEditsError"));
    } finally { setPreparing((n) => n - 1); }
  }
  const editingOrigin = editing ? originals.current.get(editing.id) : undefined;

  return (
    <div className="item-media-field" data-component="ItemMediaField">
      {value.length || preparing ? (
        <ul className="item-media-list" aria-label={t("composer.a11yAttachments")}>
          {value.map((media, index) => (
            <Tile key={"keep" in media ? `keep-${media.keep}` : media.id} media={media} itemId={itemId} disabled={disabled}
              onEdit={"keep" in media || media.kind === "video" ? undefined : () => setEditing(media)}
              uploadPhase={"keep" in media ? "uploaded" : uploads?.state(media.id)?.phase}
              onRemove={() => {
                if (!("keep" in media)) {
                  uploads?.discard(media.id);
                  originals.current.delete(media.id);
                }
                onChange(value.filter((_, i) => i !== index));
              }} />
          ))}
          {preparing ? <li className="item-media-tile item-media-preparing" aria-label={t("composer.a11yPreparingMedia")}><span className="item-tile-badge">{t("composer.preparing")}</span></li> : null}
        </ul>
      ) : null}
      {!openRef && value.length < max ? (
        <button type="button" className="button outline item-media-add" disabled={disabled} onClick={() => input.current?.click()}>
          <UploadIcon /> {label}
        </button>
      ) : null}
      <input ref={input} type="file" hidden accept={POST_MEDIA_ACCEPT} multiple={max > 1}
        onChange={(event) => {
          const files = [...(event.currentTarget.files ?? [])];
          event.currentTarget.value = "";
          if (max === 1 && files.length) files.splice(1);
          void add(files.filter((file) => file.type.startsWith("image/") || isPostVideo(file) || /\.(heic|heif)$/i.test(file.name)));
        }} />
      {editing && <PhotoEditor source={editingOrigin?.source ?? editing.file} initial={editingOrigin?.edit}
        initialTab="draw" onCancel={() => setEditing(undefined)} onDone={(edit) => void applyEdit(editing, edit)} />}
      {error ? <p className="item-field-error" role="alert">{error}</p> : null}
    </div>
  );
}
