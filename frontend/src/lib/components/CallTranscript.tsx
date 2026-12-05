/**
 * A call's transcript in the chat (docs/specs/voice-transcription.md "D. Calls"): the sections the
 * transcribing participant's app made on device, synced end-to-end encrypted after the call. One
 * item per call ("Call transcript · 2 sections"), each section expandable with its lines and who
 * said them ("You" or the person's name). Shown inside the message bubble, so it can be deleted,
 * copied or replied to like any message. No summaries. Apple: `CallTranscriptView`.
 */
import { personById } from "#lib/demo";
import { callDuration } from "#lib/calls/state";
import type { Message } from "#lib/types";
import CallIcon from "./CallIcons";
import "./CallTranscript.css";

/** "You" or the speaker's name: in a one-to-one chat its title (`other`), else the person's name. */
export function speakerName(speaker: string, other?: string) {
  if (speaker === "me") return "You";
  if (other) return other;
  const person = personById(speaker);
  return person?.id === speaker ? person.name : "Someone";
}
export function transcriptTitle(sections: number) {
  return sections === 1 ? "Call transcript · 1 section" : `Call transcript · ${sections} sections`;
}

export default function CallTranscript({ message, otherName }: { message: Message; otherName?: string }) {
  const transcript = message.callTranscript!;
  return (
    <div className="call-transcript" data-component="CallTranscript">
      <p className="call-transcript-head">
        <CallIcon name="transcribe" size={18} />
        <strong>{transcriptTitle(transcript.sections.length)}</strong>
      </p>
      <p className="call-transcript-note">{transcript.media === "video" ? "Video call" : "Voice call"} · transcribed on device</p>
      {transcript.sections.map((section, index) => {
        const time = new Date(section.startedAt).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
        return (
          <details key={index} className="call-transcript-section" data-component="CallTranscript">
            <summary data-component="CallTranscript">
              <span>Section {index + 1}</span>
              <small>{time} · {callDuration(section.seconds)}</small>
            </summary>
            {section.lines.length ? (
              <ol className="call-transcript-lines">
                {section.lines.map((line, i) => (
                  <li key={i} data-speaker={line.speaker === "me" ? "me" : "other"}>
                    <strong>{speakerName(line.speaker, otherName)}</strong> {line.text}
                  </li>
                ))}
              </ol>
            ) : <p className="call-transcript-empty">Nothing was said in this section.</p>}
          </details>
        );
      })}
      {transcript.truncated ? <p className="call-transcript-note">The end of this transcript was too long to sync.</p> : null}
    </div>
  );
}
