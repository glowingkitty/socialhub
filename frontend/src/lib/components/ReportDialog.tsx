import { useState } from "react";
import Modal from "#lib/Modal";
import type { ReportReason, ReportTarget } from "#lib/backend/types";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { PRIORITY_REASONS } from "#lib/report-reasons";
import type { PlainKey } from "#lib/moderation-copy";
import { t } from "#lib/i18n";
import "./ReportDialog.css";

/** Impersonation is about an account: profiles, messages and message requests, not posts. */
export const reportReasons = (kind: ReportTarget["kind"]) =>
  REPORT_REASONS.filter(([value]) => value !== "impersonation" || kind !== "post");

export const REPORT_REASONS: [ReportReason, PlainKey][] = [
  ["harassment", "moderation.reasonHarassment"],
  ["hate", "moderation.reasonHate"],
  ["threat", "moderation.reasonThreat"],
  ["violence", "moderation.reasonViolence"],
  ["sexual", "moderation.reasonSexual"],
  // Priority reasons: a person reviews them first (lib/report-reasons.ts).
  ...PRIORITY_REASONS,
  ["self_harm", "moderation.reasonSelfHarm"],
  ["disinformation", "moderation.reasonDisinformation"],
  ["toxic", "moderation.reasonToxic"],
  ["spam", "moderation.reasonSpamAdvertising"],
  ["other", "moderation.reasonSomethingElse"],
];

interface Props {
  kind: ReportTarget["kind"];
  /** The post or message is end-to-end encrypted (its content is disclosed with the report). */
  encrypted: boolean;
  onSend: (reason: ReportReason, note: string) => Promise<void>;
  onClose: () => void;
  /** What is reported, when it is not a plain post ("event", "project"). */
  noun?: Noun;
}

type Noun = "post" | "profile" | "message" | "message request" | "sticker" | "event" | "project";
const NOUN: Record<ReportTarget["kind"], Noun> = { post: "post", profile: "profile", message: "message", message_request: "message request" };
/** "Report post" and what leaves the device, per thing reported. */
const COPY: Record<Noun, { title: PlainKey; encrypted: PlainKey }> = {
  post: { title: "moderation.reportPost", encrypted: "moderation.encryptedPost" },
  profile: { title: "moderation.reportProfile", encrypted: "moderation.encryptedProfile" },
  message: { title: "moderation.reportMessage", encrypted: "moderation.encryptedMessage" },
  "message request": { title: "moderation.reportMessageRequest", encrypted: "moderation.encryptedMessageRequest" },
  sticker: { title: "moderation.reportSticker", encrypted: "moderation.encryptedSticker" },
  event: { title: "moderation.reportEvent", encrypted: "moderation.encryptedEvent" },
  project: { title: "moderation.reportProject", encrypted: "moderation.encryptedProject" },
};

/** Report a post, profile or chat message; says plainly what leaves the device. */
export default function ReportDialog({ kind, encrypted, onSend, onClose, noun: named }: Props) {
  const [reason, setReason] = useState<ReportReason | null>(null);
  const [note, setNote] = useState("");
  const [sending, setSending] = useState(false);
  const [error, setError] = useState("");
  const [guidelines, setGuidelines] = useState(false);
  const copy = COPY[named ?? NOUN[kind]];
  return (
    <Modal className="report-dialog" aria-label={t(copy.title)} onClose={onClose} data-component="ReportDialog">
      <form method="dialog" onSubmit={async (event) => {
        event.preventDefault();
        if (!reason || sending) return;
        setSending(true);
        setError("");
        try {
          await onSend(reason, note.trim());
          onClose();
        } catch (failure) {
          setError((failure as Error)?.message?.includes("429") ? t("moderation.reportRateLimited") : t("moderation.reportError"));
          setSending(false);
        }
      }}>
        <h2>{t(copy.title)}</h2>
        <fieldset>
          <legend>{t("moderation.whatsWrong")}</legend>
          {reportReasons(kind).map(([value, label]) => (
            <label key={value} className="report-reason" data-reason={value}>
              <input type="radio" name="reason" value={value} checked={reason === value} onChange={() => setReason(value)} />
              {t(label)}
            </label>
          ))}
        </fieldset>
        <label className="report-note">
          {t("moderation.reportNote")}
          <textarea rows={2} maxLength={1000} value={note} onChange={(event) => setNote(event.currentTarget.value)} />
        </label>
        <p className="report-disclosure">
          {encrypted
            ? t(copy.encrypted)
            : t("moderation.checkedAutomatically")}{" "}
          {kind === "post" ? <>{t("moderation.hiddenForYou")}{" "}</> : null}
          {t("moderation.reportedNotTold")}{" "}
          <a href="/legal/guidelines" onClick={(event) => { event.preventDefault(); setGuidelines(true); }}>{t("composer.communityGuidelines")}</a>
        </p>
        {error && <p className="report-error" role="alert">{error}</p>}
        <div className="report-actions">
          <button type="button" className="button" onClick={onClose} disabled={sending}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={!reason || sending}>{t(sending ? "moderation.sending" : "moderation.sendReport")}</button>
        </div>
      </form>
      {guidelines && <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} />}
    </Modal>
  );
}
