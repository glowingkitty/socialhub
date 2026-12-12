/**
 * A call's AI summary in the chat (docs/specs/voice-transcription.md "Summaries"): bullets made on a
 * participant's device from the call's transcript (Apple Intelligence or a downloaded offline
 * model), synced end-to-end encrypted. Shown inside the message bubble with the AI sparkle, so it
 * can be deleted like any message. Apple: `CallSummaryView`.
 */
import { t } from "#lib/i18n";
import type { Message } from "#lib/types";
import "./CallTranscript.css";

export function Sparkle() {
  return (
    <svg className="call-summary-sparkle" viewBox="0 0 16 16" aria-hidden="true" focusable="false" data-component="CallSummary">
      <path fill="currentColor" d="M6 3.5 7.5 8l4.5 1.5-4.5 1.5L6 15.5 4.5 11 0 9.5 4.5 8 6 3.5Zm7-3 1 3 2 1-2 1-1 3-1-3-2-1 2-1 1-3Z" />
    </svg>
  );
}

export default function CallSummary({ message }: { message: Message }) {
  const summary = message.callSummary!;
  return (
    <div className="call-transcript call-summary" data-component="CallSummary">
      <p className="call-transcript-head" role="heading" aria-level={3}>
        <Sparkle />
        <strong>{t("calls.summaryTitle")}</strong>
      </p>
      <ul className="call-summary-bullets">
        {summary.bullets.map((bullet, index) => <li key={index}>{bullet}</li>)}
      </ul>
      <p className="call-transcript-note">{summary.model === "apple" ? t("calls.summaryNoteApple") : t("calls.summaryNoteOffline")}</p>
    </div>
  );
}
