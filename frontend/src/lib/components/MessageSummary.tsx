import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { t } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import { isSummaryEligible, summaryParagraph, type SummaryKind } from "#lib/message-summary";
import { cancelSummary, loadSummary, runSummary, shareTo, summaryKey, useSummary, useSummaryModel, useSummaryRequest, useSummariesShown, type SummaryFailure, type SummaryPhase } from "#lib/summaries";
import type { MessageSummaryRecord, SummaryModel } from "#lib/types";
import "./MessageSummary.css";

type Props = {
  chatId: string;
  messageId: string;
  /** `text`, `voice-0`, `pdf-0`: what is summarised (summaries.ts). */
  part: string;
  /** The summary shared in the chat (from any participant's device), if there is one. */
  shared?: MessageSummaryRecord;
  text: string;
  lang?: string;
  kind?: SummaryKind;
  /** Voice messages above the length threshold summarise by themselves; text only through "Summarize". */
  auto?: boolean;
  followingPlayback?: boolean;
  forceFull?: boolean;
  /** Fixture summaries (demo and tests). */
  suppliedSummary?: readonly string[];
  /** When the message was sent: newer ones are summarised first. */
  sentAt?: number;
  children: ReactNode;
};

export const Sparkle = () => (
  <svg viewBox="0 0 16 16" aria-hidden="true" focusable="false">
    <path fill="currentColor" d="M6 3.5 7.5 8l4.5 1.5-4.5 1.5L6 15.5 4.5 11 0 9.5 4.5 8 6 3.5Zm7-3 1 3 2 1-2 1-1 3-1-3-2-1 2-1Z" />
  </svg>
);

export function SummaryProgress({ phase, progress, onCancel }: { phase: SummaryPhase; progress: number | null; onCancel: () => void }) {
  const phaseLabel = phase === "loading" ? t("voice.summaryLoading") : phase === "reading" ? t("voice.summaryReading") : t("voice.summarising");
  const label = phase === "generating" && progress !== null
    ? t("voice.summaryProgress", { percent: formatNumber(progress, { style: "percent" }) })
    : phaseLabel;
  return (
    <div className="message-summary-progress" role="status" data-component="MessageSummary">
      <span className="message-summary-progress-label"><Sparkle />{label}</span>
      <progress max={1} value={progress ?? undefined} aria-label={phaseLabel} />
      <button type="button" className="message-summary-toggle" data-component="MessageSummary" onClick={onCancel}>{t("common.cancel")}</button>
    </div>
  );
}

export function SummaryErrorNote({ reason }: { reason: SummaryFailure }) {
  const messages = {
    short: "voice.summaryShort", unavailable: "voice.summaryUnavailable", load: "voice.summaryLoadFailed",
    context: "voice.summaryContext", empty: "voice.summaryEmpty", rejected: "voice.summaryRejected",
    source: "voice.summarySourceFailed", runtime: "voice.summaryRuntimeFailed",
  } as const;
  return <p className="message-summary-note" role="status">{t(messages[reason])}</p>;
}

const MODEL_NAMES: Partial<Record<SummaryModel, string>> = {
  "gemma-4-e2b": "Gemma 4 E2B", "afm-core-advanced": "Apple Intelligence", "qwen3.5-2b": "Qwen3.5 2B", "qwen3.5-0.8b": "Qwen3.5 0.8B",
};

export function summaryNote(model: SummaryModel) {
  const name = MODEL_NAMES[model];
  if (name) return t("voice.summaryProcessed", { model: name });
  switch (model) {
    case "browser": return t("calls.summaryNoteBrowser");
    case "offline": return t("calls.summaryNoteOffline");
    default: return null;
  }
}

export default function MessageSummary({ chatId, messageId, part, shared, text, lang, kind = "voice", auto, followingPlayback, forceFull, suppliedSummary, sentAt, children }: Props) {
  const key = summaryKey(chatId, messageId, part);
  const state = useSummary(key);
  const request = useSummaryRequest(key);
  const wanted = useSummariesShown() || !!request;
  const model = useSummaryModel();
  const [fullPreference, setFullPreference] = useState<boolean>();
  const showFull = forceFull || (fullPreference ?? followingPlayback ?? false);
  const contentId = useId();
  // This device's newest one until it is shared, else the chat's (made on any participant's device).
  const summary = !wanted ? "" : suppliedSummary?.length ? summaryParagraph(suppliedSummary)
    : state.status === "done" ? state.text : shared?.text ?? "";
  const note = state.status === "done" ? summaryNote("browser") : shared && !suppliedSummary ? summaryNote(shared.model) : null;
  const showingSummary = !!summary && !showFull;
  const hasShared = useRef(!!shared);
  hasShared.current = !!shared;

  useEffect(() => {
    if (text.trim()) void loadSummary(key, text, shareTo(chatId, { target: messageId, part }), !!shared);
  }, [key, text]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    // Automatic only when nobody in the chat has shared one yet; checked again before sharing.
    if (!auto || !model || suppliedSummary || shared || !isSummaryEligible(text) || state.status !== "idle") return;
    void runSummary(key, kind, lang, async () => text,
      { share: shareTo(chatId, { target: messageId, part }), stillWanted: () => !hasShared.current, manual: false, sentAt });
    // Only a new text or a newly available model starts an automatic summary.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [auto, model, key, text]);
  useEffect(() => {
    if (!request || !text.trim()) return;
    setFullPreference(undefined);
    // "Summarize again" replaces the shown summary for everyone.
    void runSummary(key, kind, lang, async () => text, { share: shareTo(chatId, { target: messageId, part }), again: !!shared || state.status === "done" });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [request]);

  return (
    <div className="message-summary" data-component="MessageSummary">
      {state.status === "working" && <SummaryProgress phase={state.phase} progress={state.progress} onCancel={() => cancelSummary(key)} />}
      <div id={contentId}>
        {showingSummary ? (
          <>
            <div className="message-summary-label" role="heading" aria-level={3} data-component="MessageSummary">
              <Sparkle />
              {t("voice.summaryTitle")}
            </div>
            <p className="message-summary-text" lang={lang} data-component="MessageSummary">{summary}</p>
            {note && <p className="message-summary-note" data-component="MessageSummary">{note}</p>}
          </>
        ) : children}
      </div>
      {state.status === "failed" && <SummaryErrorNote reason={state.reason} />}
      {summary && !forceFull ? (
        <button type="button" className="message-summary-toggle" aria-controls={contentId} aria-expanded={showFull}
          onClick={() => setFullPreference(!showFull)} data-component="MessageSummary">
          {showFull ? t("voice.showSummary") : part.startsWith("voice-") ? t("calls.cardShowTranscript") : t("voice.summaryShowFull")}
        </button>
      ) : null}
    </div>
  );
}
