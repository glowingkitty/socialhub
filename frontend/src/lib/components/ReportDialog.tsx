import { useState } from "react";
import Modal from "#lib/Modal";
import type { ReportReason, ReportTarget } from "#lib/backend/types";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { PRIORITY_REASONS } from "#lib/report-reasons";
import "./ReportDialog.css";

/** Impersonation is about an account: profiles, messages and message requests, not posts. */
export const reportReasons = (kind: ReportTarget["kind"]) =>
  REPORT_REASONS.filter(([value]) => value !== "impersonation" || kind !== "post");

export const REPORT_REASONS: [ReportReason, string][] = [
  ["harassment", "Harassment or bullying"],
  ["hate", "Hate or racism"],
  ["threat", "Threat of violence"],
  ["violence", "Graphic violence"],
  ["sexual", "Sexual content"],
  // Priority reasons: a person reviews them first (lib/report-reasons.ts).
  ...PRIORITY_REASONS,
  ["self_harm", "Encourages self-harm"],
  ["disinformation", "False conspiracy claims"],
  ["toxic", "Insulting or abusive"],
  ["spam", "Spam or advertising"],
  ["other", "Something else"],
];

interface Props {
  kind: ReportTarget["kind"];
  /** The post or message is end-to-end encrypted (its content is disclosed with the report). */
  encrypted: boolean;
  onSend: (reason: ReportReason, note: string) => Promise<void>;
  onClose: () => void;
  /** What is reported, when it is not a plain post ("event", "project"). */
  noun?: string;
}

const NOUN: Record<ReportTarget["kind"], string> = { post: "post", profile: "profile", message: "message", message_request: "message request" };

/** Report a post, profile or chat message; says plainly what leaves the device. */
export default function ReportDialog({ kind, encrypted, onSend, onClose, noun: named }: Props) {
  const [reason, setReason] = useState<ReportReason | null>(null);
  const [note, setNote] = useState("");
  const [sending, setSending] = useState(false);
  const [error, setError] = useState("");
  const [guidelines, setGuidelines] = useState(false);
  const noun = named ?? NOUN[kind];
  return (
    <Modal className="report-dialog" aria-label={`Report ${noun}`} onClose={onClose} data-component="ReportDialog">
      <form method="dialog" onSubmit={async (event) => {
        event.preventDefault();
        if (!reason || sending) return;
        setSending(true);
        setError("");
        try {
          await onSend(reason, note.trim());
          onClose();
        } catch (failure) {
          setError((failure as Error)?.message?.includes("429") ? "You sent many reports recently. Try again later." : "Couldn’t send the report. Try again.");
          setSending(false);
        }
      }}>
        <h2>Report {noun}</h2>
        <fieldset>
          <legend>What’s wrong with it?</legend>
          {reportReasons(kind).map(([value, label]) => (
            <label key={value} className="report-reason" data-reason={value}>
              <input type="radio" name="reason" value={value} checked={reason === value} onChange={() => setReason(value)} />
              {label}
            </label>
          ))}
        </fieldset>
        <label className="report-note">
          Anything else we should know? (optional)
          <textarea rows={2} maxLength={1000} value={note} onChange={(event) => setNote(event.currentTarget.value)} />
        </label>
        <p className="report-disclosure">
          {encrypted
            ? `This ${noun} is end-to-end encrypted. To report it, your device sends this ${noun}’s text and photos to SocialHub so they can be checked automatically and by a person. Nothing else is shared.`
            : `SocialHub checks it automatically and a person reviews your report.`}{" "}
          {kind === "post" ? "It’s hidden for you straight away. " : ""}
          The person you report isn’t told who reported them.{" "}
          <a href="/legal/guidelines" onClick={(event) => { event.preventDefault(); setGuidelines(true); }}>Community Guidelines</a>
        </p>
        {error && <p className="report-error" role="alert">{error}</p>}
        <div className="report-actions">
          <button type="button" className="button" onClick={onClose} disabled={sending}>Cancel</button>
          <button type="submit" className="button primary" disabled={!reason || sending}>{sending ? "Sending…" : "Send report"}</button>
        </div>
      </form>
      {guidelines && <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} />}
    </Modal>
  );
}
