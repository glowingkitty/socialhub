/**
 * A statement of reasons (docs/specs/posting.md "Strikes"), shown to the person a decision is
 * about: what was decided, why (category and the guideline section), that automated means were
 * used, and how to appeal, with an Appeal button that sends `post_appeal`. Native:
 * StatementOfReasons.swift.
 */
import { useState } from "react";
import type { ModerationStatement } from "#lib/types";
import { LegalDialog } from "#lib/legal/LegalDocument";
import "./StatementOfReasons.css";

/** Guideline categories in plain words. */
export const CATEGORY_LABELS: Record<string, string> = {
  harassment: "Harassment or bullying",
  hate: "Hate",
  violence: "Violence",
  threat: "Threat of violence",
  sexual: "Sexual content",
  child_safety: "Endangering a child",
  sextortion: "Threatening to share intimate images",
  intimate_image: "Intimate image shared without consent",
  fake_image: "Fake or AI image of a real person",
  impersonation: "Impersonation",
  self_harm: "Encouraging self-harm",
  disinformation: "False conspiracy claims",
  toxic: "Insulting or abusive content",
  illegal: "Illegal content or trade",
  spam: "Spam or ads",
  other: "Something else",
};
export const categoryLabel = (category: string | undefined) =>
  (category && CATEGORY_LABELS[category]) || "Our community guidelines";

type Noun = "post" | "comment" | "edit" | "account";

function decided(statement: ModerationStatement, noun: Noun) {
  switch (statement.decision) {
    case "removed": return noun === "comment" ? "Your comment was removed. Only you can see it." : "Your post was removed. Only you can see it.";
    case "not_published":
      return noun === "edit" ? "Your edit wasn’t published. Your post shows the previous version."
        : noun === "comment" ? "Your comment wasn’t published. Only you can see it."
        : "Your post wasn’t published.";
    case "held": return noun === "edit" ? "Your edit is waiting for review. Your post shows the previous version until then." : "Waiting for review. Only you can see it until then.";
    case "strike": return "A strike was added to your account.";
    case "public_pause": return "Public posting is paused for your account.";
    case "suspended": return "Your account is suspended.";
    default: return "A moderation decision was made.";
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
    <section className="statement" data-component="StatementOfReasons" data-decision={statement.decision} aria-label="Why this happened">
      <p className="statement-decision"><strong>{title ?? decided(statement, noun)}</strong></p>
      <dl>
        {category || statement.reason ? <>
          <dt>Why</dt>
          <dd>
            {category ? <>{categoryLabel(category)}. </> : null}
            {statement.reason ? <>{statement.reason} </> : null}
            <a href={statement.guideline || "/legal/guidelines"} data-guideline={category || "rules"}
              onClick={(event) => { event.preventDefault(); setGuidelines(true); }}>
              Read the guideline{category ? `: ${categoryLabel(category)}` : ""}
            </a>
          </dd>
        </> : null}
        <dt>How it was decided</dt>
        <dd>{statement.automated_note ?? (statement.automated ? "This decision was made automatically by our moderation system." : "A person made this decision.")}</dd>
        {statement.appeal?.how ? <>
          <dt>If you think this is a mistake</dt>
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
            setError(/429|rate/.test(String((failure as Error)?.message)) ? "You sent many appeals recently. Try again later." : "Couldn’t send your appeal. Try again.");
          } finally {
            setSending(false);
          }
        }}>{sending ? "Sending…" : "Appeal"}</button>
      ) : null}
      {error ? <p className="statement-error" role="alert">{error}</p> : null}
      {sent === "pending" ? <p className="statement-sent" role="status">Appeal sent. A person will review it.</p> : null}
      {guidelines ? <LegalDialog doc="guidelines" section={category || "rules"} onClose={() => setGuidelines(false)} /> : null}
    </section>
  );
}

/** The appeal's state in words; with the decision date, "A person reviewed your appeal on …". */
export function appealState(status: string, decidedAt?: string | null) {
  const on = decidedAt ? ` on ${new Date(decidedAt).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric" })}` : "";
  if (status === "upheld") return on ? `A person reviewed your appeal${on} and accepted it.` : "Your appeal was accepted.";
  if (status === "rejected") return `A person reviewed your appeal${on} and kept the decision.`;
  return "You appealed. A person is reviewing it.";
}
