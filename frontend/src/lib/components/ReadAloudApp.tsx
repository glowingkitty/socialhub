import { useId } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import { testFlightInvite } from "#lib/navigation";
import "./ReadAloudApp.css";

export default function ReadAloudApp({ onClose }: { onClose: () => void }) {
  const title = useId();
  const description = useId();
  return (
          <Modal className="modal read-aloud-app-sheet" aria-labelledby={title}
        aria-describedby={description} onClose={onClose} data-component="ReadAloudApp">
        <h2 id={title}>{t("voice.readAloud")}</h2>
        <p id={description}>{t("voice.readAloudAppNote")}</p>
        <div className="read-aloud-app-actions">
          <button type="button" className="button outline" onClick={onClose} autoFocus>{t("common.close")}</button>
          <a className="button primary" href={testFlightInvite} target="_blank" rel="noopener noreferrer">{t("voice.readAloudGetApp")}</a>
        </div>
      </Modal>
  );
}
