import { useId, useState } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import { testFlightInvite } from "#lib/navigation";
import "./ReadAloudApp.css";

export default function ReadAloudApp({ onRead, onStop }: { onRead?: (unavailable: () => void) => boolean; onStop?: () => void }) {
  const [open, setOpen] = useState(false);
  const title = useId();
  const description = useId();
  const close = () => setOpen(false);
  return (
    <>
      <button type="button" className="read-aloud-app-play" aria-label={t(onStop ? "voice.stopSpeaking" : "voice.readAloud")}
        aria-haspopup={onStop ? undefined : "dialog"} aria-expanded={open} onClick={() => {
          if (onStop) onStop();
          else if (!onRead?.(() => setOpen(true))) setOpen(true);
        }} data-component="ReadAloudApp">
        <span className="read-aloud-app-icon" data-component="ReadAloudApp">
          <svg viewBox="0 0 16 16" aria-hidden="true" focusable="false">
            <path fill="currentColor" d={onStop ? "M4 4h8v8H4z" : "M5 2.7v10.6L13 8Z"} />
          </svg>
        </span>
      </button>
      {open && <Modal className="modal read-aloud-app-sheet" aria-labelledby={title}
        aria-describedby={description} onClose={close} data-component="ReadAloudApp">
        <h2 id={title}>{t("voice.readAloud")}</h2>
        <p id={description}>{t("voice.readAloudAppNote")}</p>
        <div className="read-aloud-app-actions">
          <button type="button" className="button outline" onClick={close} autoFocus>{t("common.close")}</button>
          <a className="button primary" href={testFlightInvite} target="_blank" rel="noopener noreferrer">{t("voice.readAloudGetApp")}</a>
        </div>
      </Modal>}
    </>
  );
}
