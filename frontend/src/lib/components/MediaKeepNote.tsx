/**
 * The one-time note for web-only accounts (docs/specs/media-sync.md "6. Web"), shown above the
 * composer the first time a chat shows "Available for N more days · Get the app to keep it".
 * Dismissed once per browser (`media-sync.ts` `dismissKeepNote`).
 * Apple has no counterpart: the native apps keep media on the device.
 */
import { t } from "#lib/i18n";
import "./MediaKeepNote.css";

export interface MediaKeepNoteProps {
  onDismiss: () => void;
}

export default function MediaKeepNote({ onDismiss }: MediaKeepNoteProps) {
  return (
    <div className="media-keep-note" role="note" aria-label={t("settings.keepNoteLabel")} data-component="MediaKeepNote">
      <p data-component="MediaKeepNote">
        {t("settings.keepNoteText")}
      </p>
      <button type="button" onClick={onDismiss} data-component="MediaKeepNote">{t("common.ok")}</button>
    </div>
  );
}
