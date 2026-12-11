import { UploadIcon } from "./ImageUpload";
import { useEffect, useReducer, useRef, useState } from "react";
import { backend } from "#lib/backend";
import { REAL_BACKEND } from "#lib/backend/mode";
import type { ItemMedia } from "#lib/backend/types";
import { POST_MEDIA_ACCEPT, isPostVideo, preparePostMedia, type PreparedPostMedia } from "#lib/demo-post-media";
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
}

function Tile({ media, itemId, onRemove, disabled, uploadPhase }: { media: ItemMedia; itemId?: string; onRemove: () => void; disabled?: boolean; uploadPhase?: string }) {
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
  const noun = video ? "video" : "photo";
  return (
    <li className="item-media-tile" data-upload={uploadPhase} data-component="ItemMediaField">
      <img ref={image} alt={video ? "Video preview" : "Photo preview"} />
      {uploadPhase === "uploaded" && <span className="item-tile-done" role="img" aria-label={`${noun} uploaded`}>✓</span>}
      <button type="button" aria-label={`Remove ${noun}`} disabled={disabled} onClick={onRemove}>×</button>
    </li>
  );
}

/**
 * Photos and videos for an event cover or a project: prepared on this device exactly like post
 * media (three photo sizes, videos transcoded with a poster and still frames), then uploaded
 * encrypted in the background (real build) before the item is saved.
 */
export default function ItemMediaField({ max, value, onChange, itemId, label, disabled, preview, onBusy }: Props) {
  const input = useRef<HTMLInputElement>(null);
  const [preparing, setPreparing] = useState(0);
  const [error, setError] = useState("");
  const [, rerender] = useReducer((n: number) => n + 1, 0);
  const uploads = REAL_BACKEND && !preview ? backend().posts.uploads : undefined;
  useEffect(() => uploads?.subscribe(rerender), [uploads]);
  useEffect(() => onBusy?.(preparing > 0), [preparing]);
  const latest = useRef(value);
  latest.current = value;

  async function add(files: File[]) {
    setError("");
    const room = max - latest.current.length;
    const chosen = files.slice(0, Math.max(0, room));
    if (files.length > room) setError(max === 1 ? "An event has one cover photo or video." : `Up to ${max} photos and videos.`);
    for (const file of chosen) {
      setPreparing((n) => n + 1);
      try {
        const prepared: PreparedPostMedia = await preparePostMedia(file);
        uploads?.add(prepared);
        const next = max === 1 ? [prepared] : [...latest.current, prepared];
        latest.current = next;
        onChange(next);
      } catch (failure) {
        setError(failure instanceof Error && failure.message ? failure.message : "Couldn’t prepare that file.");
      } finally {
        setPreparing((n) => n - 1);
      }
    }
  }

  return (
    <div className="item-media-field" data-component="ItemMediaField">
      {value.length || preparing ? (
        <ul className="item-media-list" aria-label="Attachments">
          {value.map((media, index) => (
            <Tile key={"keep" in media ? `keep-${media.keep}` : media.id} media={media} itemId={itemId} disabled={disabled}
              uploadPhase={"keep" in media ? "uploaded" : uploads?.state(media.id)?.phase}
              onRemove={() => {
                if (!("keep" in media)) uploads?.discard(media.id);
                onChange(value.filter((_, i) => i !== index));
              }} />
          ))}
          {preparing ? <li className="item-media-tile item-media-preparing" aria-label="Preparing media…"><span className="item-tile-badge">Preparing…</span></li> : null}
        </ul>
      ) : null}
      {value.length < max ? (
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
      {error ? <p className="item-field-error" role="alert">{error}</p> : null}
    </div>
  );
}
