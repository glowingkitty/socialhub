/**
 * The one-time note for web-only accounts (docs/specs/media-sync.md "6. Web"), shown above the
 * composer the first time a chat shows "Available for N more days · Get the app to keep it".
 * Dismissed once per browser (`media-sync.ts` `dismissKeepNote`).
 * Apple has no counterpart: the native apps keep media on the device.
 */
import "./MediaKeepNote.css";

export interface MediaKeepNoteProps {
  onDismiss: () => void;
}

export default function MediaKeepNote({ onDismiss }: MediaKeepNoteProps) {
  return (
    <div className="media-keep-note" role="note" aria-label="Keeping photos and videos" data-component="MediaKeepNote">
      <p data-component="MediaKeepNote">
        Photos and videos are kept on the server for 30 days. Install the app on your phone to keep them for good.
      </p>
      <button type="button" onClick={onDismiss} data-component="MediaKeepNote">OK</button>
    </div>
  );
}
