/**
 * Removal request form (DSA Art. 16 notice and action; owner decision 6 Dec 2026, fix 7;
 * docs/specs/removal-requests.md). Anyone can use it, with or without an account: at the public
 * address /removal-request and in Settings → Request removal. It asks what the request is about
 * (a link or where it is), the reason, an explanation, a contact email (used only to answer) and
 * a statement of good faith, then shows the confirmation of receipt with its reference.
 * Native: RemovalRequestForm.swift.
 */
import { useId, useState } from "react";
import type { RemovalReason, RemovalReceipt, RemovalRequest } from "#lib/backend/types";
import { REMOVAL_REASONS } from "#lib/report-reasons";
import "./RemovalRequestForm.css";

interface Props {
  submit: (request: RemovalRequest) => Promise<RemovalReceipt>;
  /** Previews: start with this confirmation. */
  receipt?: RemovalReceipt;
}

export const GOOD_FAITH = "I believe in good faith that the information in this request is accurate and complete.";

function failure(error: unknown) {
  const message = String((error as Error)?.message ?? error);
  if (/429|rate/.test(message)) return "You sent many requests recently. Try again later.";
  if (/invalid_email/.test(message)) return "Enter a valid email address.";
  return "Couldn’t send the request. Try again.";
}

/** The public page at /removal-request: no account, no sign-in, nothing else of the app. */
export function RemovalRequestPage({ submit }: Pick<Props, "submit">) {
  return (
    <main className="removal-page" data-page="removal-request">
      <nav className="legal-nav" aria-label="SocialHub">
        <a href="/#people" className="legal-back">‹ Back to SocialHub</a>
        <a href="/legal/guidelines">Community Guidelines</a>
      </nav>
      <h1>Request removal of content</h1>
      <RemovalRequestForm submit={submit} />
    </main>
  );
}

export default function RemovalRequestForm({ submit, receipt: initial }: Props) {
  const [about, setAbout] = useState("");
  const [reason, setReason] = useState<RemovalReason | null>(null);
  const [explanation, setExplanation] = useState("");
  const [email, setEmail] = useState("");
  const [goodFaith, setGoodFaith] = useState(false);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState("");
  const [receipt, setReceipt] = useState<RemovalReceipt | null>(initial ?? null);
  const ids = useId();
  const ready = !!about.trim() && !!reason && !!explanation.trim() && /\S+@\S+\.\S+/.test(email.trim()) && goodFaith;

  if (receipt) {
    return (
      <section className="removal-request" data-component="RemovalRequestForm" data-step="received">
        <div className="removal-receipt" role="status">
          <h2>We received your request</h2>
          <p>A person will review it and answer you by email.</p>
          <p className="removal-reference">Reference: <span data-reference>{receipt.id}</span></p>
          <p className="removal-hint">We also sent this confirmation to your email address.</p>
        </div>
        <button type="button" className="button" onClick={() => {
          setReceipt(null);
          setAbout("");
          setReason(null);
          setExplanation("");
          setGoodFaith(false);
          setError("");
        }}>Send another request</button>
      </section>
    );
  }

  return (
    <form className="removal-request" data-component="RemovalRequestForm" data-step="form" noValidate onSubmit={async (event) => {
      event.preventDefault();
      if (!ready || !reason || sending) return;
      setSending(true);
      setError("");
      try {
        setReceipt(await submit({ about: about.trim(), reason, explanation: explanation.trim(), email: email.trim(), goodFaith }));
      } catch (problem) {
        setError(failure(problem));
      } finally {
        setSending(false);
      }
    }}>
      <p className="removal-intro">
        Ask us to remove something on SocialHub: an intimate image of you, a threat to share one, a fake or AI image
        of you, an account pretending to be you or someone else, something that endangers a child, or other illegal
        content. You don’t need an account.
      </p>
      <p className="removal-hint">If someone is in immediate danger, call the police first.</p>
      <label className="removal-field">
        What is it about?
        <span className="removal-hint" id={`${ids}-about`}>A link to the post, profile or message, or where you saw it.</span>
        <textarea rows={2} maxLength={2000} value={about} aria-describedby={`${ids}-about`} onChange={(event) => setAbout(event.currentTarget.value)} />
      </label>
      <fieldset className="removal-reasons">
        <legend>Why should it be removed?</legend>
        {REMOVAL_REASONS.map(([value, label]) => (
          <label key={value} className="removal-reason" data-reason={value}>
            <input type="radio" name={`${ids}-reason`} value={value} checked={reason === value} onChange={() => setReason(value)} />
            {label}
          </label>
        ))}
      </fieldset>
      <label className="removal-field">
        Explain why
        <span className="removal-hint" id={`${ids}-why`}>What it shows and why it is illegal or harms you. Don’t attach the image.</span>
        <textarea rows={4} maxLength={4000} value={explanation} aria-describedby={`${ids}-why`} onChange={(event) => setExplanation(event.currentTarget.value)} />
      </label>
      <label className="removal-field">
        Your email
        <span className="removal-hint" id={`${ids}-email`}>We use it only to confirm we received your request and to answer you.</span>
        <input type="email" autoComplete="email" maxLength={254} value={email} aria-describedby={`${ids}-email`} onChange={(event) => setEmail(event.currentTarget.value)} />
      </label>
      <label className="removal-good-faith">
        <input type="checkbox" checked={goodFaith} onChange={(event) => setGoodFaith(event.currentTarget.checked)} />
        {GOOD_FAITH}
      </label>
      <p className="removal-hint">
        We keep your request for six months after our decision, then delete it.{" "}
        <a href="/legal/privacy">Privacy Policy</a>
      </p>
      {error ? <p className="removal-error" role="alert">{error}</p> : null}
      <div className="removal-actions">
        <button type="submit" className="button primary" disabled={!ready || sending}>{sending ? "Sending…" : "Send request"}</button>
      </div>
    </form>
  );
}
