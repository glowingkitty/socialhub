import { t } from "#lib/i18n";
import "./SpeakNewMessages.css";

export default function SpeakNewMessages({ onSpeak }: { onSpeak: () => void }) {
  return (
    <div className="speak-new-messages" data-component="SpeakNewMessages">
      <button type="button" onClick={onSpeak} data-component="SpeakNewMessages">
        <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true">
          <path fill="currentColor" d="M5 2.7v10.6L13 8Z" />
        </svg>
        {t("voice.speakNewMessages")}
      </button>
    </div>
  );
}
