/**
 * A call's transcript in the chat (docs/specs/voice-transcription.md "D. Calls"): made on the
 * transcribing participant's device and synced end-to-end encrypted after the call. Shown as one
 * continuous transcript (no sections): each line has its time, the speaker's small picture and
 * name. Collapsed to the first lines by default; expanding shows everything and a Download
 * button that makes a text file with times and names on this device (share sheet on phones, a
 * download elsewhere). Shown inside the message bubble, so it can be deleted, copied or replied
 * to like any message. A rough one (made in a browser) says so. Its AI summary is its own message
 * (CallSummary); until one exists, a note says it is added later (`summaryPending`).
 * Apple: `CallTranscriptView`.
 */
import { useId, useState } from "react";
import { personById } from "#lib/demo";
import { t } from "#lib/i18n";
import { formatDateTime } from "#lib/i18n/format";
import { avatarSrc } from "#lib/media";
import { clockLabel, saveTranscriptFile, transcriptEntries, transcriptFileName, transcriptFileText } from "#lib/calls/transcript-view";
import type { Message } from "#lib/types";
import CallIcon from "./CallIcons";
import { Sparkle } from "./CallSummary";
import "./CallTranscript.css";

/** Lines shown while the transcript is collapsed. */
export const COLLAPSED_LINES = 3;

/** "You" or the speaker's name: in a one-to-one chat its title (`other`), else the person's name. */
export function speakerName(speaker: string, other?: string) {
  if (speaker === "me") return t("calls.you");
  if (other) return other;
  const person = personById(speaker);
  return person?.id === speaker ? person.name : t("calls.someone");
}
/** The speaker's small picture: yours, the chat's picture in a one-to-one chat, else the person's. */
function speakerAvatar(speaker: string, otherAvatar?: string) {
  if (speaker === "me") return avatarSrc(personById("me"));
  if (otherAvatar !== undefined) return otherAvatar;
  const person = personById(speaker);
  return person?.id === speaker ? avatarSrc(person) : "";
}

export default function CallTranscript({ message, otherName, otherAvatar, summaryPending }: { message: Message; otherName?: string; otherAvatar?: string; summaryPending?: boolean }) {
  const transcript = message.callTranscript!;
  const [open, setOpen] = useState(false);
  const listId = useId();
  const entries = transcriptEntries(transcript);
  const shown = open ? entries : entries.slice(0, COLLAPSED_LINES);
  const started = Math.min(...transcript.sections.map((s) => s.startedAt));
  const download = () => {
    const date = formatDateTime(started);
    const text = transcriptFileText(t("calls.transcriptFileHeader", { date }), entries, (s) => speakerName(s, otherName));
    void saveTranscriptFile(text, transcriptFileName(started));
  };
  return (
    <div className="call-transcript" data-component="CallTranscript" data-open={open || undefined}>
      <p className="call-transcript-head">
        <CallIcon name="transcribe" size={18} />
        <strong>{t("calls.transcriptHeading")}</strong>
      </p>
      <p className="call-transcript-note">{transcript.media === "video" ? t("calls.transcriptNoteVideo") : t("calls.transcriptNoteVoice")}</p>
      {transcript.rough ? <p className="call-transcript-note" data-rough="true">{t("calls.transcriptRough")}</p> : null}
      {entries.length ? (
        <ol id={listId} className="call-transcript-lines" data-collapsed={!open || undefined}>
          {shown.map((entry, i) => {
            const name = speakerName(entry.speaker, otherName);
            const avatar = speakerAvatar(entry.speaker, otherAvatar);
            return (
              <li key={i} data-speaker={entry.speaker === "me" ? "me" : "other"}>
                {avatar ? <img className="call-transcript-avatar" src={avatar} alt="" /> : <span className="call-transcript-avatar" aria-hidden="true" />}
                <div className="call-transcript-line">
                  <p className="call-transcript-who">
                    <strong>{name}</strong>
                    <time>{clockLabel(entry.seconds)}</time>
                  </p>
                  <p className="call-transcript-text">{entry.text}</p>
                </div>
              </li>
            );
          })}
        </ol>
      ) : <p className="call-transcript-empty">{t("calls.transcriptEmpty")}</p>}
      {entries.length ? (
        <div className="call-transcript-actions">
          <button type="button" className="call-transcript-toggle" aria-expanded={open} aria-controls={listId} onClick={() => setOpen(!open)}>
            {open ? t("calls.transcriptCollapse") : t("calls.transcriptExpand", { count: entries.length })}
          </button>
          {open ? (
            <button type="button" className="call-transcript-download" onClick={download} title={t("calls.a11yTranscriptDownloadHint")}>
              <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              {t("calls.transcriptDownload")}
            </button>
          ) : null}
        </div>
      ) : null}
      {transcript.truncated ? <p className="call-transcript-note">{t("calls.transcriptTruncated")}</p> : null}
      {summaryPending ? <p className="call-transcript-pending" data-component="CallTranscript"><Sparkle />{t("calls.summaryPending")}</p> : null}
    </div>
  );
}
