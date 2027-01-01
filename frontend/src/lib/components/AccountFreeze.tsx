/**
 * The top of Moderation status while the account is frozen for a verified threat (owner, 1 Jan
 * 2027; docs/specs/posting.md "Freeze"): what happened, what still works, and "This is wrong",
 * the one request for a human review per freeze. Native: `AccountFreezeView` in
 * ModerationStatusView.swift.
 */
import { useId, useState } from "react";
import { t } from "#lib/i18n";
import type { AccountFreeze as Freeze } from "#lib/backend/types";

export default function AccountFreeze({ freeze, onReview }: { freeze: Freeze; onReview?: (note: string) => Promise<void> }) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [asked, setAsked] = useState(false);
  const [failed, setFailed] = useState(false);
  const review = freeze.review ?? (asked ? "open" : null);
  async function send() {
    if (!onReview || busy) return;
    setBusy(true);
    setFailed(false);
    try {
      await onReview(note.trim());
      setAsked(true);
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  }
  return (
    <section className="moderation-freeze" aria-labelledby={id} data-freeze={review ?? "new"}>
      <h3 id={id}>{t("moderation.frozenTitle")}</h3>
      <p>{t("moderation.frozenBody")}</p>
      {review ? <p role="status"><strong>{t(review === "open" ? "moderation.frozenAsked" : "moderation.frozenKept")}</strong></p> : <>
        <p>{t("moderation.frozenAskOnce")}</p>
        {open ? <>
          <label htmlFor={`${id}-note`}>{t("moderation.frozenNote")}</label>
          <textarea id={`${id}-note`} rows={3} maxLength={2000} value={note} disabled={busy} onChange={(event) => setNote(event.target.value)} />
          <button type="button" className="button primary" disabled={busy} aria-busy={busy || undefined} onClick={() => void send()}>{t("moderation.frozenSend")}</button>
        </> : <button type="button" className="button" onClick={() => setOpen(true)}>{t("moderation.frozenWrong")}</button>}
        {failed ? <p role="alert">{t("moderation.frozenSendError")}</p> : null}
      </>}
    </section>
  );
}
