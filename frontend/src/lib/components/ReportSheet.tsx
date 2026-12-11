/**
 * Report a post or comment (owner request, 30 Nov 2026): a short sheet with the categories
 * (priority reasons since 6 Dec 2026: a person reviews them first, the model never dismisses them).
 * Picking one is the confirmation; the answer comes back within seconds ("Removed", "doesn't
 * break the guidelines", or "a person will look at it"). Either way it offers Hide, Block the
 * author and Request human review. Native: ReportSheet.swift.
 */
import { useEffect, useRef, useState } from "react";
import PostSheet from "./PostSheet";
import type { ReportAnswer, ReportCategory } from "#lib/backend/types";
import { categoryLabel } from "./StatementOfReasons";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { PRIORITY_REASONS } from "#lib/report-reasons";
import "./ReportSheet.css";

export const REPORT_CATEGORIES: [ReportCategory, string][] = [
  ["harassment", "Harassment"],
  ["hate", "Hate"],
  ["violence", "Violence"],
  ["sexual", "Sexual content"],
  // Priority reasons: a person reviews them first. Impersonation is reported on the profile.
  ...PRIORITY_REASONS.filter(([value]) => value !== "impersonation"),
  ["spam", "Spam or ads"],
  ["other", "Other"],
];

export interface ReportSheetActions {
  report: (category: ReportCategory) => Promise<ReportAnswer>;
  humanReview: (reportId: string) => Promise<void>;
  hide: () => Promise<void>;
  /** Absent when the author can't be blocked here (yourself, a sample post). */
  block?: () => Promise<void> | void;
}

interface Props extends ReportSheetActions {
  noun: "post" | "comment";
  /** End-to-end encrypted: reporting sends this one item's content. */
  encrypted: boolean;
  authorName: string;
  /** Closed: `gone` when it is no longer shown to you (hidden, removed or blocked). */
  onClose: (gone: boolean) => void;
  /** Previews: start with this answer. */
  answer?: ReportAnswer;
  lookup?: () => Promise<ReportAnswer | null>;
}

type Step = { at: "choose" | "loading" | "lookup-error" } | { at: "checking"; category: ReportCategory } | { at: "answer"; answer: ReportAnswer } | { at: "error"; category: ReportCategory; message: string };

export default function ReportSheet({ noun, encrypted, authorName, onClose, report, humanReview, hide, block, answer: initial, lookup }: Props) {
  const [step, setStep] = useState<Step>(initial ? { at: "answer", answer: initial } : { at: lookup ? "loading" : "choose" });
  const [lookupAttempt, setLookupAttempt] = useState(0);
  const [hidden, setHidden] = useState(false);
  const [blocked, setBlocked] = useState(false);
  const [confirmBlock, setConfirmBlock] = useState(false);
  const [review, setReview] = useState<"" | "sending" | "sent" | "failed">("");
  const [busy, setBusy] = useState(false);
  const [guidelines, setGuidelines] = useState(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const gone = hidden || blocked || (step.at === "answer" && step.answer.result === "removed");
  const Noun = noun === "post" ? "Post" : "Comment";

  useEffect(() => {
    if (!lookup || initial) return;
    let active = true;
    void lookup().then((answer) => {
      if (active) setStep(answer ? { at: "answer", answer } : { at: "choose" });
    }).catch(() => {
      if (active) setStep({ at: "lookup-error" });
    });
    return () => { active = false; };
  }, [initial, lookup, lookupAttempt]);

  async function choose(category: ReportCategory) {
    setStep({ at: "checking", category });
    try {
      const answer = await report(category);
      setStep({ at: "answer", answer });
    } catch (failure) {
      const message = String((failure as Error)?.message ?? failure);
      setStep({ at: "error", category, message: /429|rate/.test(message) ? "You sent many reports recently. Try again later." : "Couldn’t send the report. Try again." });
    }
    requestAnimationFrame(() => heading.current?.focus({ preventScroll: true }));
  }

  const result = step.at === "answer" ? step.answer : null;
  const reportedAt = result?.reported_at ? new Date(result.reported_at) : undefined;
  const reportedTime = reportedAt && Number.isFinite(reportedAt.getTime())
    ? new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" }).format(reportedAt) : undefined;
  const title = !result ? `Report ${noun}`
    : result.result === "removed" ? "Removed — it breaks the community guidelines"
    : result.result === "allowed" ? `This ${noun} doesn’t break the community guidelines`
    : "We’ll have a person look at it";

  return (
    <PostSheet label={`Report ${noun}`} closeLabel="Close" onClose={() => onClose(gone)}>
      <div className="report-sheet" data-component="ReportSheet" data-step={step.at} data-result={result?.result}>
        <h2 ref={heading} tabIndex={-1}>{title}</h2>
        {step.at === "loading" ? <p role="status">Looking up reports…</p> : null}
        {step.at === "lookup-error" ? <>
          <p role="alert">Couldn’t load the report. Try again.</p>
          <button type="button" className="button" onClick={() => {
            setStep({ at: "loading" });
            setLookupAttempt((count) => count + 1);
          }}>Try again</button>
        </> : null}
        {step.at === "choose" || step.at === "checking" || step.at === "error" ? <>
          <p className="report-sheet-hint" id="report-sheet-hint">What’s wrong with this {noun}? Tap one to send the report.</p>
          <ul className="report-sheet-categories" aria-describedby="report-sheet-hint" aria-busy={step.at === "checking" || undefined}>
            {REPORT_CATEGORIES.map(([value, label]) => (
              <li key={value}>
                <button type="button" className="report-sheet-category" data-category={value}
                  disabled={step.at === "checking"} aria-pressed={(step.at === "checking" || step.at === "error") && step.category === value}
                  onClick={() => void choose(value)}>{label}</button>
              </li>
            ))}
          </ul>
          {step.at === "checking" ? <p className="report-sheet-status" role="status">Checking…</p> : null}
          {step.at === "error" ? <p className="report-sheet-error" role="alert">{step.message}</p> : null}
          <p className="report-sheet-note">
            {encrypted ? `This ${noun} is end-to-end encrypted. Reporting it sends this ${noun}’s text and photos to SocialHub to check it. Nothing else is shared. ` : ""}
            {authorName} isn’t told who reported it.{" "}
            <a href="/legal/guidelines" onClick={(event) => { event.preventDefault(); setGuidelines(true); }}>Community Guidelines</a>
          </p>
        </> : null}
        {result ? <>
          <div className="report-sheet-answer" role="status">
            {result.result === "removed" ? <p>{`Thanks for reporting. It’s hidden for everyone now${result.category ? ` (${categoryLabel(result.category).toLowerCase()})` : ""}.`}</p>
              : result.result === "allowed" ? <p>Thanks for reporting. We checked it and it stays up.</p>
              : <p>Thanks for reporting. It stays up while a person decides.</p>}
            {reportedTime ? <p>Reported <time dateTime={result.reported_at}>{reportedTime}</time></p> : null}
            {result.stored && !reportedTime ? <p className="report-sheet-stored">This {noun} was checked before. This is the same answer.</p> : null}
          </div>
          <div className="report-sheet-actions" role="group" aria-label="What you can do">
            {result.result !== "removed" ? (
              <button type="button" className="button" disabled={hidden || busy} onClick={async () => {
                setBusy(true);
                try { await hide(); setHidden(true); } finally { setBusy(false); }
              }}>{hidden ? `${Noun} hidden` : `Hide this ${noun}`}</button>
            ) : null}
            {block && !confirmBlock ? (
              <button type="button" className="button" disabled={blocked || busy} onClick={() => setConfirmBlock(true)}>
                {blocked ? `${authorName} blocked` : `Block ${authorName}`}
              </button>
            ) : null}
            {block && confirmBlock ? (
              <div className="report-sheet-confirm" role="group" aria-label={`Block ${authorName}?`}>
                <p>You won’t see posts or comments from {authorName} anymore. They aren’t told.</p>
                <div>
                  <button type="button" className="button" onClick={() => setConfirmBlock(false)}>Cancel</button>
                  <button type="button" className="button primary" onClick={async () => {
                    await block();
                    setBlocked(true);
                    setConfirmBlock(false);
                  }}>Block</button>
                </div>
              </div>
            ) : null}
            {result.result === "removed" || result.result === "allowed" ? (
              <button type="button" className="button" disabled={review === "sending" || review === "sent"} onClick={async () => {
                setReview("sending");
                try { await humanReview(result.id); setReview("sent"); } catch { setReview("failed"); }
              }}>{review === "sent" ? "Human review requested" : review === "sending" ? "Sending…" : "Request human review"}</button>
            ) : null}
          </div>
          {review === "sent" ? <p className="report-sheet-status" role="status">Sent. A person will look at it and decide.</p> : null}
          {review === "failed" ? <p className="report-sheet-error" role="alert">Couldn’t send it. Try again.</p> : null}
          {blocked ? <p className="report-sheet-status" role="status">{authorName} is blocked.</p> : null}
          <button type="button" className="button primary report-sheet-done" onClick={() => onClose(gone)}>Done</button>
        </> : null}
      </div>
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </PostSheet>
  );
}
