import { useRef, useState } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import { modelBytes, modelSize, type DownloadProgress } from "#lib/read-aloud/model";
import type { SpeechState } from "#lib/read-aloud/player";
import "./ReadAloudButton.css";

export function SpeechDownloadDialog({ onConfirm, onClose }: { onConfirm: () => void; onClose: () => void }) {
  return (
    <Modal className="storage-confirm read-aloud-sheet" aria-label={t("voice.speechDownloadAsk")} onClose={onClose} data-component="ReadAloud">
      <h2 data-component="ReadAloud">{t("voice.speechDownloadAsk")}</h2>
      <p data-component="ReadAloud">{t("voice.speechDownloadNote", { size: modelSize })}</p>
      <div className="storage-confirm-actions" data-component="ReadAloud">
        <button type="button" onClick={onClose} autoFocus data-component="ReadAloud">{t("common.cancel")}</button>
        <button type="button" onClick={onConfirm} data-component="ReadAloud">{t("chats.downloadButton")}</button>
      </div>
    </Modal>
  );
}

export function SpeechDetails({ progress, onCancel, onClose }: {
  progress: DownloadProgress; onCancel: () => void; onClose: () => void;
}) {
  const size = (n: number) => formatNumber(n / 1e6, { maximumFractionDigits: 1 });
  return (
    <Modal className="storage-confirm read-aloud-sheet" aria-label={t("voice.speechDownloadDetails")} onClose={onClose} data-component="ReadAloud">
      <h2 data-component="ReadAloud">{t("voice.speechDownloadDetails")}</h2>
      <p data-component="ReadAloud">{t("voice.speechDownloadAmount", { received: size(progress.bytes), total: size(modelBytes) })}</p>
      <progress value={progress.bytes} max={modelBytes} aria-label={t("voice.speechDownloading")} />
      <p data-component="ReadAloud">{progress.waiting ? t("voice.speechWaitingForWifi") : t("voice.speechDownloadSpeed", { speed: size(progress.speed) })}</p>
      <div className="storage-confirm-actions" data-component="ReadAloud">
        <button type="button" onClick={onClose} autoFocus data-component="ReadAloud">{t("common.close")}</button>
        <button type="button" onClick={() => { onClose(); onCancel(); }} data-component="ReadAloud">{t("voice.speechDownloadCancel")}</button>
      </div>
    </Modal>
  );
}

export function speechError(error: SpeechState["error"]) {
  switch (error) {
    case "download": return t("voice.speechDownloadFailed");
    case "remove": return t("voice.speechRemoveFailed");
    case "playback": return t("voice.speakMessageFailed");
    case "unavailable": return t("voice.speechUnavailable");
  }
}

interface Props {
  speaking?: boolean;
  disabled?: boolean;
  progress?: DownloadProgress;
  error?: SpeechState["error"];
  confirmation?: boolean;
  onPlay: () => void;
  onConfirm: () => void;
  onDismiss: () => void;
  onCancel: () => void;
}

export default function ReadAloudButton({ speaking, disabled, progress, error, confirmation, onPlay, onConfirm, onDismiss, onCancel }: Props) {
  const [details, setDetails] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  if (!progress && details) setDetails(false);
  const percent = progress ? Math.min(100, Math.round(progress.bytes * 100 / modelBytes)) : 0;
  const label = progress ? t("voice.speechDownloadProgress", { percent })
    : speaking ? t("voice.stopSpeaking") : t("voice.speakMessage");
  return (
    <span className="read-aloud-control" data-component="ReadAloud">
      <button ref={button} type="button" className="read-aloud-play" disabled={disabled}
        aria-label={label} title={label} aria-haspopup={progress ? "dialog" : undefined}
        onClick={(event) => {
          event.stopPropagation();
          if (progress) setDetails(true);
          else onPlay();
        }} data-component="ReadAloud">
        {progress && <svg className="read-aloud-ring" viewBox="0 0 32 32" aria-hidden="true">
          <circle cx="16" cy="16" r="14.5" className="read-aloud-track" />
          <circle cx="16" cy="16" r="14.5" pathLength="100" strokeDasharray={100}
            strokeDashoffset={100 - progress.bytes * 100 / modelBytes} transform="rotate(-90 16 16)" />
        </svg>}
        <svg viewBox="0 0 24 24" width="15" height="15" aria-hidden="true">
          <path fill="currentColor" d={speaking ? "M6 6h12v12H6z" : "M8 5.5v13l11-6.5z"} />
        </svg>
      </button>
      {error && <span className="read-aloud-error" role="status" data-component="ReadAloud">{speechError(error)}</span>}
      {confirmation && <SpeechDownloadDialog onConfirm={onConfirm} onClose={onDismiss} />}
      {progress && details && <SpeechDetails progress={progress} onCancel={onCancel} onClose={() => { setDetails(false); requestAnimationFrame(() => button.current?.focus()); }} />}
    </span>
  );
}
