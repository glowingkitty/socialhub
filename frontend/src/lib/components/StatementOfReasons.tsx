/**
 * A statement of reasons (docs/specs/posting.md "Strikes"), shown to the person a decision is
 * about: what was decided, why (category and the guideline section), that automated means were
 * used, and how to appeal, with an Appeal button that sends `post_appeal`. Native:
 * StatementOfReasons.swift.
 */
import { useState } from "react";
import type { ModerationStatement } from "#lib/types";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { t, type MessageKey } from "#lib/i18n";
import { longDate } from "#lib/moderation-copy";
import "./StatementOfReasons.css";

/** Guideline categories in plain words. */
export const CATEGORY_LABELS: Record<string, MessageKey> = {
  harassment: "moderation.labelHarassment",
  hate: "moderation.labelHate",
  violence: "moderation.labelViolence",
  threat: "moderation.labelThreat",
  sexual: "moderation.labelSexual",
  child_safety: "moderation.labelChildSafety",
  sextortion: "moderation.labelSextortion",
  intimate_image: "moderation.labelIntimateImage",
  fake_image: "moderation.labelFakeImage",
  impersonation: "moderation.labelImpersonation",
  self_harm: "moderation.labelSelfHarm",
  disinformation: "moderation.labelDisinformation",
  toxic: "moderation.labelToxic",
  illegal: "moderation.labelIllegal",
  spam: "moderation.labelSpam",
  other: "moderation.labelOther",
};
export const categoryLabel = (category: string | undefined) =>
  t((category && CATEGORY_LABELS[category]) || "moderation.labelGuidelines");

type Noun = "post" | "comment" | "edit" | "account";

function decided(statement: ModerationStatement, noun: Noun) {
  switch (statement.decision) {
    case "removed": return t(noun === "comment" ? "moderation.decidedRemovedComment" : "moderation.decidedRemovedPost");
    case "not_published":
      return t(noun === "edit" ? "moderation.decidedEditNotPublished"
        : noun === "comment" ? "moderation.decidedCommentNotPublished"
        : "moderation.decidedPostNotPublished");
    case "held": return t(noun === "edit" ? "moderation.decidedEditHeld" : "moderation.decidedHeld");
    case "strike": return t("moderation.decidedStrike");
    case "public_pause": return t("moderation.decidedPublicPause");
    case "suspended": return t("moderation.decidedSuspended");
    default: return t("moderation.decidedOther");
  }
}

interface Props {
  statement: ModerationStatement;
  /** What it is about (wording only). */
  noun?: Noun;
  /** The appeal's state, if one was sent ("pending", "upheld", "rejected"). */
  appeal?: string | null;
  /** When a person decided the appeal (never who; the moderator audit log keeps that). */
  appealDecidedAt?: string | null;
  /** Sends the appeal; absent when this decision is appealed elsewhere (account restrictions). */
  onAppeal?: () => Promise<void>;
  /** Heading level text; defaults to the decision. */
  title?: string;
}

export default function StatementOfReasons({ statement, noun = "post", appeal, appealDecidedAt, onAppeal, title }: Props) {
  const [sending, setSending] = useState(false);
  const [sent, setSent] = useState(appeal ?? null);
  const [error, setError] = useState("");
  const [guidelines, setGuidelines] = useState(false);
  const category = statement.category && statement.category !== "none" ? statement.category : "";
  const appealable = !!onAppeal && !!statement.appeal?.route;
  return (
    <section className="statement" data-component="StatementOfReasons" data-decision={statement.decision} aria-label={t("moderation.a11yWhy")}>
      <p className="statement-decision"><strong>{title ?? decided(statement, noun)}</strong></p>
      <dl>
        {category || statement.reason ? <>
          <dt>{t("moderation.why")}</dt>
          <dd>
            {category ? <>{t("moderation.categorySentence", { category: categoryLabel(category) })} </> : null}
            {statement.reason ? <>{statement.reason} </> : null}
            <a href={statement.guideline || "/legal/guidelines"} data-guideline={category || "rules"}
              onClick={(event) => { event.preventDefault(); setGuidelines(true); }}>
              {category ? t("moderation.readGuidelineNamed", { category: categoryLabel(category) }) : t("moderation.readGuideline")}
            </a>
          </dd>
        </> : null}
        <dt>{t("moderation.howDecided")}</dt>
        <dd>{statement.automated_note ?? t(statement.automated ? "moderation.decidedAutomatically" : "moderation.decidedByPerson")}</dd>
        {statement.appeal?.how ? <>
          <dt>{t("moderation.ifMistake")}</dt>
          <dd>{sent ? appealState(sent, sent === appeal ? appealDecidedAt : null) : statement.appeal.how}</dd>
        </> : null}
      </dl>
      {appealable && !sent ? (
        <button type="button" className="button statement-appeal" disabled={sending} onClick={async () => {
          setSending(true);
          setError("");
          try {
            await onAppeal!();
            setSent("pending");
          } catch (failure) {
            setError(/429|rate/.test(String((failure as Error)?.message)) ? t("moderation.appealRateLimited") : t("moderation.appealError"));
          } finally {
            setSending(false);
          }
        }}>{t(sending ? "moderation.sending" : "moderation.appeal")}</button>
      ) : null}
      {error ? <p className="statement-error" role="alert">{error}</p> : null}
      {sent === "pending" ? <p className="statement-sent" role="status">{t("moderation.appealSent")}</p> : null}
      {guidelines ? <LegalDialog doc="guidelines" section={category || "rules"} onClose={() => setGuidelines(false)} /> : null}
    </section>
  );
}

/** The appeal's state in words; with the decision date, "A person reviewed your appeal on …". */
export function appealState(status: string, decidedAt?: string | null) {
  const date = decidedAt ? longDate(decidedAt) : "";
  if (status === "upheld") return date ? t("moderation.appealAcceptedOn", { date }) : t("moderation.appealAccepted");
  if (status === "rejected") return date ? t("moderation.appealRejectedOn", { date }) : t("moderation.appealRejected");
  return t("moderation.appealPending");
}
