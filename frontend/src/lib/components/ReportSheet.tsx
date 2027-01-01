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
import type { PlainKey } from "#lib/moderation-copy";
import { language, t } from "#lib/i18n";
import { formatDateTime } from "#lib/i18n/format";
import "./ReportSheet.css";

export const REPORT_CATEGORIES: [ReportCategory, PlainKey][] = [
  ["harassment", "moderation.categoryHarassmentShort"],
  ["hate", "moderation.categoryHateShort"],
  ["threat", "moderation.reasonThreat"],
  ["violence", "moderation.categoryViolenceShort"],
  ["sexual", "moderation.categorySexualShort"],
  // Priority reasons: a person reviews them first. Impersonation is reported on the profile.
  ...PRIORITY_REASONS.filter(([value]) => value !== "impersonation"),
  ["spam", "moderation.categorySpamShort"],
  ["other", "moderation.categoryOtherShort"],
];

/** A category label inside a sentence: lowercase, except in German (nouns keep their capital). */
export const inSentence = (label: string) => language() === "de" ? label : label.toLowerCase();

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
  const post = noun === "post";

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
      setStep({ at: "error", category, message: /429|rate/.test(message) ? t("moderation.reportRateLimited") : t("moderation.reportError") });
    }
    requestAnimationFrame(() => heading.current?.focus({ preventScroll: true }));
  }

  const result = step.at === "answer" ? step.answer : null;
  const reportedAt = result?.reported_at ? new Date(result.reported_at) : undefined;
  const reportedTime = reportedAt && Number.isFinite(reportedAt.getTime())
    ? formatDateTime(reportedAt) : undefined;
  const title = t(!result ? (post ? "moderation.reportPost" : "moderation.reportComment")
    : result.result === "removed" ? "moderation.reportRemovedTitle"
    : result.result === "allowed" ? (post ? "moderation.reportAllowedPost" : "moderation.reportAllowedComment")
    : "moderation.reportReviewTitle");

  return (
    <PostSheet label={t(post ? "moderation.reportPost" : "moderation.reportComment")} closeLabel={t("common.close")} onClose={() => onClose(gone)}>
      <div className="report-sheet" data-component="ReportSheet" data-step={step.at} data-result={result?.result}>
        <h2 ref={heading} tabIndex={-1}>{title}</h2>
        {step.at === "loading" ? <p role="status">{t("moderation.reportLookup")}</p> : null}
        {step.at === "lookup-error" ? <>
          <p role="alert">{t("moderation.reportLookupFailed")}</p>
          <button type="button" className="button" onClick={() => {
            setStep({ at: "loading" });
            setLookupAttempt((count) => count + 1);
          }}>{t("common.retry")}</button>
        </> : null}
        {step.at === "choose" || step.at === "checking" || step.at === "error" ? <>
          <p className="report-sheet-hint" id="report-sheet-hint">{t(post ? "moderation.reportHintPost" : "moderation.reportHintComment")}</p>
          <ul className="report-sheet-categories" aria-describedby="report-sheet-hint" aria-busy={step.at === "checking" || undefined}>
            {REPORT_CATEGORIES.map(([value, label]) => (
              <li key={value}>
                <button type="button" className="report-sheet-category" data-category={value}
                  disabled={step.at === "checking"} aria-pressed={(step.at === "checking" || step.at === "error") && step.category === value}
                  onClick={() => void choose(value)}>{t(label)}</button>
              </li>
            ))}
          </ul>
          {step.at === "checking" ? <p className="report-sheet-status" role="status">{t("moderation.checking")}</p> : null}
          {step.at === "error" ? <p className="report-sheet-error" role="alert">{step.message}</p> : null}
          <p className="report-sheet-note">
            {encrypted ? <>{t(post ? "moderation.reportEncryptedPostSheet" : "moderation.reportEncryptedCommentSheet")}{" "}</> : null}
            {t("moderation.reportNotTold", { name: authorName })}{" "}
            <a href="/legal/guidelines" onClick={(event) => { event.preventDefault(); setGuidelines(true); }}>{t("composer.communityGuidelines")}</a>
          </p>
        </> : null}
        {result ? <>
          <div className="report-sheet-answer" role="status">
            {result.result === "removed" ? <p>{result.category ? t("moderation.reportRemovedCategory", { category: inSentence(categoryLabel(result.category)) }) : t("moderation.reportRemoved")}</p>
              : result.result === "allowed" ? <p>{t("moderation.reportAllowed")}</p>
              : <p>{t("moderation.reportPending")}</p>}
            {reportedTime ? <p>{t("moderation.reportedLabel")} <time dateTime={result.reported_at}>{reportedTime}</time></p> : null}
            {result.stored && !reportedTime ? <p className="report-sheet-stored">{t(post ? "moderation.reportStoredPost" : "moderation.reportStoredComment")}</p> : null}
          </div>
          <div className="report-sheet-actions" role="group" aria-label={t("moderation.a11yWhatYouCanDo")}>
            {result.result !== "removed" ? (
              <button type="button" className="button" disabled={hidden || busy} onClick={async () => {
                setBusy(true);
                try { await hide(); setHidden(true); } finally { setBusy(false); }
              }}>{t(hidden ? (post ? "moderation.postHidden" : "moderation.commentHidden") : (post ? "moderation.hidePost" : "moderation.hideComment"))}</button>
            ) : null}
            {block && !confirmBlock ? (
              <button type="button" className="button" disabled={blocked || busy} onClick={() => setConfirmBlock(true)}>
                {t(blocked ? "moderation.personBlocked" : "moderation.blockPerson", { name: authorName })}
              </button>
            ) : null}
            {block && confirmBlock ? (
              <div className="report-sheet-confirm" role="group" aria-label={t("moderation.blockQuestion", { name: authorName })}>
                <p>{t("moderation.blockConfirm", { name: authorName })}</p>
                <div>
                  <button type="button" className="button" onClick={() => setConfirmBlock(false)}>{t("common.cancel")}</button>
                  <button type="button" className="button primary" onClick={async () => {
                    await block();
                    setBlocked(true);
                    setConfirmBlock(false);
                  }}>{t("moderation.block")}</button>
                </div>
              </div>
            ) : null}
            {result.id && (result.result === "removed" || result.result === "allowed") ? (
              <button type="button" className="button" disabled={review === "sending" || review === "sent"} onClick={async () => {
                setReview("sending");
                try { await humanReview(result.id); setReview("sent"); } catch { setReview("failed"); }
              }}>{t(review === "sent" ? "moderation.reviewRequested" : review === "sending" ? "moderation.sending" : "moderation.requestReview")}</button>
            ) : null}
          </div>
          {review === "sent" ? <p className="report-sheet-status" role="status">{t("moderation.reviewSent")}</p> : null}
          {review === "failed" ? <p className="report-sheet-error" role="alert">{t("moderation.reviewFailed")}</p> : null}
          {blocked ? <p className="report-sheet-status" role="status">{t("moderation.personIsBlocked", { name: authorName })}</p> : null}
          <button type="button" className="button primary report-sheet-done" onClick={() => onClose(gone)}>{t("common.done")}</button>
        </> : null}
      </div>
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </PostSheet>
  );
}
