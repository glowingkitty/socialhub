import { useEffect, useState } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import { modelBytes, modelSize } from "#lib/read-aloud/model";
import {
  cancelSpeechDownload, checkSpeechModel, confirmSpeechDownload, dismissSpeechDownload, openSpeechFromSettings, removeSpeechModel, useSpeech,
} from "#lib/read-aloud/player";
import { SpeechDetails, SpeechDownloadDialog, speechError } from "./ReadAloudButton";

export default function ReadAloudStorage() {
  const state = useSpeech();
  const [details, setDetails] = useState(false);
  const [removing, setRemoving] = useState(false);
  useEffect(checkSpeechModel, []);
  return (
    <section className="storage-settings" aria-label={t("voice.readAloud")} data-component="ReadAloudStorage">
      <h3 data-component="ReadAloudStorage">{t("voice.readAloud")}</h3>
      <p className="note" data-component="ReadAloudStorage">{t("voice.speechModelSize", { size: modelSize })}</p>
      {state.phase === "missing" && <button className="storage-delete" onClick={openSpeechFromSettings} data-component="ReadAloudStorage">
        {t("voice.speechDownloadAction")}
      </button>}
      {state.phase === "ready" && <button className="storage-delete" onClick={() => setRemoving(true)} data-component="ReadAloudStorage">
        {t("voice.speechRemoveAction")}
      </button>}
      {state.phase === "removing" && <p role="status">{t("voice.speechRemoving")}</p>}
      {state.progress && <>
        <progress value={state.progress.bytes} max={modelBytes} aria-label={t("voice.speechDownloading")} />
        <button className="storage-delete" onClick={() => setDetails(true)} data-component="ReadAloudStorage">
          {t("voice.speechDownloadDetails")}
        </button>
      </>}
      {state.error && <p role="status">{speechError(state.error)}</p>}
      {state.confirmation && !state.owner && <SpeechDownloadDialog onConfirm={confirmSpeechDownload} onClose={dismissSpeechDownload} />}
      {state.progress && details && <SpeechDetails progress={state.progress} onClose={() => setDetails(false)} onCancel={cancelSpeechDownload} />}
      {removing && <Modal className="storage-confirm read-aloud-sheet" aria-label={t("voice.speechRemoveAsk")}
        onClose={() => setRemoving(false)} data-component="ReadAloudStorage">
        <h2 data-component="ReadAloudStorage">{t("voice.speechRemoveAsk")}</h2>
        <p data-component="ReadAloudStorage">{t("voice.speechRemoveNote", { size: modelSize })}</p>
        <div className="storage-confirm-actions" data-component="ReadAloudStorage">
          <button onClick={() => setRemoving(false)} autoFocus data-component="ReadAloudStorage">{t("common.cancel")}</button>
          <button className="danger" onClick={() => { setRemoving(false); removeSpeechModel(); }} data-component="ReadAloudStorage">{t("common.remove")}</button>
        </div>
      </Modal>}
    </section>
  );
}
