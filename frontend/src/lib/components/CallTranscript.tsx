/**
 * A call's transcript in the chat (docs/specs/voice-transcription.md "D. Calls"): the sections the
 * transcribing participant's app made on device, synced end-to-end encrypted after the call. One
 * item per call ("Call transcript · 2 sections"), each section expandable with its lines and who
 * said them ("You" or the person's name). Shown inside the message bubble, so it can be deleted,
 * copied or replied to like any message. A rough one (made in a browser) says so. Its AI summary
 * is its own message (CallSummary); until one exists, a note says it is added later
 * (`summaryPending`). Apple: `CallTranscriptView`.
 */
import { personById } from "#lib/demo";
import { callDuration } from "#lib/calls/state";
import { t } from "#lib/i18n";
import { formatTime } from "#lib/i18n/format";
import type { Message } from "#lib/types";
import CallIcon from "./CallIcons";
import { Sparkle } from "./CallSummary";
import "./CallTranscript.css";

/** "You" or the speaker's name: in a one-to-one chat its title (`other`), else the person's name. */
export function speakerName(speaker: string, other?: string) {
  if (speaker === "me") return t("calls.you");
  if (other) return other;
  const person = personById(speaker);
  return person?.id === speaker ? person.name : t("calls.someone");
}
export function transcriptTitle(sections: number) {
  return t("calls.transcriptTitle", { count: sections });
}

export default function CallTranscript({ message, otherName, summaryPending }: { message: Message; otherName?: string; summaryPending?: boolean }) {
  const transcript = message.callTranscript!;
  return (
    <div className="call-transcript" data-component="CallTranscript">
      <p className="call-transcript-head">
        <CallIcon name="transcribe" size={18} />
        <strong>{transcriptTitle(transcript.sections.length)}</strong>
      </p>
      <p className="call-transcript-note">{transcript.media === "video" ? t("calls.transcriptNoteVideo") : t("calls.transcriptNoteVoice")}</p>
      {transcript.rough ? <p className="call-transcript-note" data-rough="true">{t("calls.transcriptRough")}</p> : null}
      {transcript.sections.map((section, index) => {
        const time = formatTime(section.startedAt, { hour: "2-digit", minute: "2-digit" });
        return (
          <details key={index} className="call-transcript-section" data-component="CallTranscript">
            <summary data-component="CallTranscript">
              <span>{t("calls.transcriptSection", { number: index + 1 })}</span>
              <small>{t("calls.transcriptSectionDetail", { time, duration: callDuration(section.seconds) })}</small>
            </summary>
            {section.lines.length ? (
              <ol className="call-transcript-lines">
                {section.lines.map((line, i) => (
                  <li key={i} data-speaker={line.speaker === "me" ? "me" : "other"}>
                    <strong>{speakerName(line.speaker, otherName)}</strong> {line.text}
                  </li>
                ))}
              </ol>
            ) : <p className="call-transcript-empty">{t("calls.transcriptSectionEmpty")}</p>}
          </details>
        );
      })}
      {transcript.truncated ? <p className="call-transcript-note">{t("calls.transcriptTruncated")}</p> : null}
      {summaryPending ? <p className="call-transcript-pending" data-component="CallTranscript"><Sparkle />{t("calls.summaryPending")}</p> : null}
    </div>
  );
}
