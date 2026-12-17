/**
 * One card per connected call (Marco, 13 Dec 2026; docs/specs/voice-transcription.md "The call
 * card"; grouping in `#lib/calls/call-card`). Header: voice or video, start time and length. Then
 * the AI summary with the sparkle, "Summarising…" while it is being made, a two-line preview of
 * the transcript when no summary will come, or nothing without a transcript. "Show full
 * transcript" opens one continuous transcript (time, small picture and name per line, no
 * sections) and, only while it is open, Download (a text file made on this device). Transcripts
 * and summaries stay end-to-end encrypted and are read only on the device. Apple: `CallCardView`.
 */
import { useEffect, useId, useState } from "react";
import { personById } from "#lib/demo";
import { t } from "#lib/i18n";
import { formatDateTime } from "#lib/i18n/format";
import { avatarSrc } from "#lib/media";
import { messageTime } from "#lib/message-presentation";
import { callDuration } from "#lib/calls/state";
import { callCardBody, callCardHeaderParts, PREVIEW_LINES, SUMMARY_WAIT_MS, type CallCard as Card } from "#lib/calls/call-card";
import { clockLabel, saveTranscriptFile, transcriptEntries, transcriptFileName, transcriptFileText } from "#lib/calls/transcript-view";
import { summaryParagraph } from "#lib/message-summary";
import { cancelSummary, loadSummary, runSummary, shareTo, summaryKey, useSummariesShown, useSummary, useSummaryRequest } from "#lib/summaries";
import CallIcon from "./CallIcons";
import { SummaryErrorNote, SummaryProgress, summaryNote } from "./MessageSummary";
import "./CallScreen.css";
import "./CallTranscript.css";

/** Between the header's parts (the same in every language, like the call lines). */
const SEPARATOR = " · "; // i18n-ignore: separator

export function Sparkle() {
  return (
    <svg className="call-summary-sparkle" viewBox="0 0 16 16" aria-hidden="true" focusable="false">
      <path fill="currentColor" d="M6 3.5 7.5 8l4.5 1.5-4.5 1.5L6 15.5 4.5 11 0 9.5 4.5 8 6 3.5Zm7-3 1 3 2 1-2 1-1 3-1-3-2-1 2-1 1-3Z" />
    </svg>
  );
}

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

/** "Voice call" / "Video call" / "Group voice call" / "Group video call". */
export function callCardTitle(video: boolean, group: boolean) {
  if (group) return video ? t("calls.groupVideoTitle") : t("calls.groupVoiceTitle");
  return video ? t("calls.cardVideo") : t("calls.cardVoice");
}

/** The transcript as "Name: words" lines, for an on-device summary made here ("Summarize" in the card's menu). */
function transcriptText(entries: ReturnType<typeof transcriptEntries>, otherName?: string) {
  return entries.map((entry) => `${speakerName(entry.speaker, otherName)}: ${entry.text}`).join("\n");
}

export default function CallCard({ card, chatId, otherName, otherAvatar, now: fixedNow }: {
  card: Card; chatId?: string; otherName?: string; otherAvatar?: string; now?: number;
}) {
  const [open, setOpen] = useState(false);
  const [clock, setClock] = useState(() => Date.now());
  const now = fixedNow ?? clock;
  const listId = useId();
  const body = callCardBody(card, now);
  // "Summarising…" turns into the preview when no summary came in time.
  useEffect(() => {
    if (body !== "summarising" || fixedNow !== undefined || card.transcriptAt === null) return;
    const id = window.setTimeout(() => setClock(Date.now()), Math.max(0, card.transcriptAt + SUMMARY_WAIT_MS - Date.now()) + 50);
    return () => window.clearTimeout(id);
  }, [body, card.transcriptAt, fixedNow]);

  const transcript = card.transcript?.callTranscript;
  const entries = transcript ? transcriptEntries(transcript) : [];
  const time = card.startedAt === null ? null : messageTime({ sentAt: new Date(card.startedAt).toISOString(), time: "" }, now);
  const parts = callCardHeaderParts(card, time, callCardTitle, callDuration);
  const header = parts.join(SEPARATOR);
  // "Summarize again" in the card's menu: made here, then shared with the chat as the call's new summary
  // (it replaces the earlier one for everyone). Until it is shared (offline) it shows from this device.
  const key = summaryKey(chatId ?? "", card.id, "call");
  const local = useSummary(key);
  const request = useSummaryRequest(key);
  const source = transcriptText(entries, otherName);
  const call = transcript?.call;
  const share = chatId && call ? shareTo(chatId, { call }) : null;
  useEffect(() => { if (chatId && source) void loadSummary(key, source, share, !!card.summary); }, [key, source]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (request && source && !transcript?.truncated) void runSummary(key, "call", undefined, async () => source, { share, again: true });
  }, [request]); // eslint-disable-line react-hooks/exhaustive-deps
  const shared = card.summary?.callSummary;
  const summariesShown = useSummariesShown();
  const summary = !summariesShown ? null : local.status === "done" ? { text: local.text, model: "browser" as const }
    : shared ? { text: summaryParagraph(shared.bullets), model: shared.model } : null;
  const shown = open ? entries : body === "preview" ? entries.slice(0, PREVIEW_LINES) : [];
  const download = () => {
    const started = transcript ? Math.min(...transcript.sections.map((s) => s.startedAt)) : card.startedAt ?? Date.now();
    const text = transcriptFileText(t("calls.transcriptFileHeader", { date: formatDateTime(started) }), entries, (s) => speakerName(s, otherName));
    void saveTranscriptFile(text, transcriptFileName(started));
  };
  return (
    <article className="sc-chatspage call-card" data-component="CallCard" data-message-id={card.id} data-system="call" data-body={body} data-open={open || undefined}
      data-media={card.media} data-direction={card.outgoing ? "outgoing" : "incoming"} data-group={card.group ? "" : undefined}
      aria-label={header}>
      <p className="call-card-head">
        <CallIcon name={card.media === "video" ? "video" : "phone"} size={19} />
        {/* Each part stays on one line ("16 min 57 s" never breaks inside). */}
        <strong>{parts.map((part, i) => <span key={i} className="call-card-part">{i ? SEPARATOR + part : part}</span>)}</strong>
      </p>
      {local.status === "working" && <SummaryProgress phase={local.phase} progress={local.progress} onCancel={() => cancelSummary(key)} />}
      {summary && !open ? (
        <div className="call-card-summary">
          <p className="call-transcript-head"><Sparkle /><strong>{t("calls.summaryTitle")}</strong></p>
          <p className="call-summary-text">{summary.text}</p>
          <p className="call-transcript-note">{summaryNote(summary.model)}</p>
        </div>
      ) : local.status === "working" || open ? null : body === "summarising" ? (
        <p className="call-card-summarising" role="status"><Sparkle />{t("calls.cardSummarising")}</p>
      ) : null}
      {local.status === "failed" && <SummaryErrorNote reason={local.reason} />}
      {shown.length ? (
        <>
          {transcript?.rough ? <p className="call-transcript-note" data-rough="true">{t("calls.transcriptRough")}</p> : null}
          <ol id={listId} className="call-transcript-lines" data-collapsed={!open || undefined}>
            {shown.map((entry, i) => {
              const avatar = speakerAvatar(entry.speaker, otherAvatar);
              return (
                <li key={i} data-speaker={entry.speaker === "me" ? "me" : "other"}>
                  {avatar ? <img className="call-transcript-avatar" src={avatar} alt="" /> : <span className="call-transcript-avatar" aria-hidden="true" />}
                  <div className="call-transcript-line">
                    <p className="call-transcript-who"><strong>{speakerName(entry.speaker, otherName)}</strong><time>{clockLabel(entry.seconds)}</time></p>
                    <p className="call-transcript-text">{entry.text}</p>
                  </div>
                </li>
              );
            })}
          </ol>
        </>
      ) : null}
      {entries.length ? (
        <div className="call-transcript-actions">
          <button type="button" className="call-transcript-toggle" aria-expanded={open} aria-controls={open || shown.length ? listId : undefined} onClick={() => setOpen(!open)}>
            {open ? (summary ? t("voice.showSummary") : t("calls.transcriptCollapse")) : t("calls.cardShowTranscript")}
          </button>
          {open ? (
            <button type="button" className="call-transcript-download" onClick={download} title={t("calls.a11yTranscriptDownloadHint")}>
              <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M12 4v11m0 0-4.5-4.5M12 15l4.5-4.5M5 19h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              {t("calls.transcriptDownload")}
            </button>
          ) : null}
        </div>
      ) : null}
      {open && transcript?.truncated ? <p className="call-transcript-note">{t("calls.transcriptTruncated")}</p> : null}
    </article>
  );
}
