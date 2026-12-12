/**
 * Call transcription's controls (docs/specs/voice-transcription.md "D. Calls"), shared by the
 * one-to-one and the group call screen: the consent prompt or the status line above the controls,
 * the Transcribe toggle (glows while on), and the note under a greyed-out toggle. `nameOf` gives
 * "You" or the participant's name for a participant id.
 */
import { t, tRich } from "#lib/i18n";
import type { CallView } from "#lib/calls/state";
import { APP_URL, toggleAction, transcribeOn, transcribeStatusText } from "#lib/calls/transcribe";
import CallIcon from "./CallIcons";
import "./CallTranscribe.css";

type Action = "toggle" | "allow" | "decline";
interface Props { call: CallView; nameOf: (participant: string) => string; onTranscribe?(action: Action): void; owner: string }

export function transcribeUI(call: CallView, nameOf: (participant: string) => string) {
  const tx = call.phase === "active" ? call.transcribe : undefined;
  return {
    tx,
    text: tx ? transcribeStatusText(tx, call.me ?? "", nameOf) : null,
    action: tx ? toggleAction(tx, !!call.canTranscribe) : null,
    live: transcribeOn(tx),
  };
}

/** The prompt to allow or decline, else the status line (with the live dot while it runs). */
export function TranscribePanel({ call, nameOf, onTranscribe, owner }: Props) {
  const { tx, text, live } = transcribeUI(call, nameOf);
  if (tx?.status === "asked") {
    return (
      <div className="call-transcribe-prompt" role="alertdialog" aria-modal="false" aria-labelledby="call-transcribe-title"
        aria-describedby="call-transcribe-detail" data-component={owner}>
        <p id="call-transcribe-title" className="call-transcribe-title">{t("calls.transcribePrompt")}</p>
        <p id="call-transcribe-detail" className="call-transcribe-detail">{text}</p>
        <div className="call-transcribe-actions">
          <button type="button" className="call-transcribe-answer" onClick={() => onTranscribe?.("decline")} data-component={owner}>
            {t("calls.decline")}
          </button>
          <button type="button" className="call-transcribe-answer allow" onClick={() => onTranscribe?.("allow")} data-component={owner}>
            {t("calls.transcribeAllow")}
          </button>
        </div>
      </div>
    );
  }
  if (!text) return null;
  return (
    <p className={["call-transcribe-status", live ? "live" : ""].filter(Boolean).join(" ")} role="status" data-component={owner}>
      {live ? <span className="call-transcribe-dot" aria-hidden="true" /> : null}
      {text}
    </p>
  );
}

/** The Transcribe toggle before End call. Greyed out (with a note) when nobody here can transcribe. */
export function TranscribeToggle({ call, nameOf, onTranscribe, owner, explain, setExplain }: Props & { explain: boolean; setExplain: (f: (v: boolean) => boolean) => void }) {
  const { tx, action, live } = transcribeUI(call, nameOf);
  if (!tx) return null;
  return (
    <button type="button" data-component={owner}
      className={["call-round", "call-transcribe", live ? "live" : "", tx.status === "asking" || tx.status === "asked" ? "pending" : "", action ? "" : "unavailable"].filter(Boolean).join(" ")}
      aria-pressed={live || tx.status === "asking"}
      aria-expanded={action ? undefined : explain}
      aria-controls={action ? undefined : "call-transcribe-note"}
      aria-label={live ? t("calls.a11yStopTranscription") : tx.status === "asking" ? t("calls.a11yCancelTranscription")
        : tx.status === "asked" ? t("calls.a11yDeclineTranscription") : action ? t("calls.a11yTranscribeCall") : t("calls.a11yTranscribeUnavailable")}
      onClick={() => { if (action) onTranscribe?.("toggle"); else setExplain((v) => !v); }}>
      <CallIcon name="transcribe" size={26} />
      <span>{live ? t("calls.transcribing") : t("calls.transcribe")}</span>
    </button>
  );
}

/** Why the toggle is greyed out: nobody in the call can transcribe (this browser included). */
export function TranscribeNote({ call, nameOf, owner, explain }: Props & { explain: boolean }) {
  const { tx, action } = transcribeUI(call, nameOf);
  if (!tx || action || !explain) return null;
  return (
    <p className="call-note call-transcribe-unavailable" id="call-transcribe-note" role="status" data-component={owner}>
      {tRich("calls.transcribeUnavailable", { link: (chunks) => <a href={APP_URL} target="_blank" rel="noopener noreferrer">{chunks}</a> })}
      <br />
      {t("calls.transcribeCanStillAllow")}
    </p>
  );
}
