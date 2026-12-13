import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { t } from "#lib/i18n";
import { summarizeMessage } from "#lib/message-summary";
import "./MessageSummary.css";

type Props = {
  text: string;
  lang?: string;
  longRecording?: boolean;
  followingPlayback?: boolean;
  forceFull?: boolean;
  suppliedSummary?: readonly string[];
  children: ReactNode;
};

export default function MessageSummary({ text, lang, longRecording, followingPlayback, forceFull, suppliedSummary, children }: Props) {
  const full = useRef<HTMLDivElement>(null);
  const [eligible, setEligible] = useState(false);
  const [generated, setGenerated] = useState<string[]>([]);
  const [fullPreference, setFullPreference] = useState<boolean>();
  const showFull = forceFull || (fullPreference ?? followingPlayback ?? false);
  const contentId = useId();
  const bullets = suppliedSummary ?? generated;
  const hasSummary = bullets.length > 0;
  const showingSummary = hasSummary && !showFull;

  useEffect(() => {
    if (eligible || longRecording || suppliedSummary || showingSummary || !text.trim()) return;
    const paragraph = full.current?.querySelector("p");
    if (!paragraph) return;
    const measure = () => {
      const height = parseFloat(getComputedStyle(paragraph).lineHeight);
      if (paragraph.clientHeight > 5 * height + 1) setEligible(true);
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(paragraph);
    return () => observer.disconnect();
  }, [eligible, longRecording, suppliedSummary, showingSummary, text]);

  useEffect(() => {
    if ((!eligible && !longRecording) || suppliedSummary || !text.trim()) return;
    const controller = new AbortController();
    void summarizeMessage(text, lang, controller.signal).then((result) => {
      if (!controller.signal.aborted) setGenerated(result);
    });
    return () => controller.abort();
  }, [eligible, longRecording, suppliedSummary, text, lang]);

  return (
    <div className="message-summary" data-component="MessageSummary">
      <div id={contentId} ref={full}>
        {showingSummary ? (
          <>
            <div className="message-summary-label" role="heading" aria-level={3} data-component="MessageSummary">
              <svg viewBox="0 0 16 16" aria-hidden="true" focusable="false">
                <path fill="currentColor" d="M6 3.5 7.5 8l4.5 1.5-4.5 1.5L6 15.5 4.5 11 0 9.5 4.5 8 6 3.5Zm7-3 1 3 2 1-2 1-1 3-1-3-2-1 2-1Z" />
              </svg>
              {t("voice.summaryTitle")}
            </div>
            <ul lang={lang} data-component="MessageSummary">
              {bullets.map((bullet) => <li key={bullet} data-component="MessageSummary">{bullet}</li>)}
            </ul>
          </>
        ) : children}
      </div>
      {hasSummary && !forceFull ? (
        <button type="button" className="message-summary-toggle" aria-controls={contentId} aria-expanded={showFull}
          onClick={() => setFullPreference(!showFull)} data-component="MessageSummary">
          {showFull ? t("voice.showSummary") : t("voice.summaryShowFull")}
        </button>
      ) : null}
    </div>
  );
}
