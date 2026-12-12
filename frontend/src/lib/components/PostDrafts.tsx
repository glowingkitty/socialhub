import { useEffect, useId, useState } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import { formatRelative } from "#lib/i18n/format";
import type { DraftSummary } from "#lib/backend/types";
import { draftExcerpt } from "#lib/post-drafts";
import "./MessageSchedule.css";
import "./PostDrafts.css";

interface Props {
  /** Loads the drafts (again after a change). */
  load: () => Promise<DraftSummary[]>;
  /** Synced to the account's devices (end-to-end encrypted) or kept in this browser. */
  synced: boolean;
  /** The draft open in the composer now. */
  current?: string;
  /** Attachments are still uploading or being prepared: switching waits. */
  busy: boolean;
  /** The composer holds something: "New draft" keeps it as a draft and starts an empty one. */
  canStartNew: boolean;
  onOpen: (id: string) => Promise<void>;
  onDelete: (id: string) => Promise<void>;
  onNew: () => Promise<void>;
  onClose: () => void;
}

/** The list of unfinished posts (docs/specs/posting.md "Drafts"): open, start another, delete. */
export default function PostDrafts({ load, synced, current, busy, canStartNew, onOpen, onDelete, onNew, onClose }: Props) {
  const titleId = useId();
  const [drafts, setDrafts] = useState<DraftSummary[] | null>(null);
  const [error, setError] = useState("");
  const [working, setWorking] = useState("");
  const [confirm, setConfirm] = useState("");

  const refresh = () => load().then((list) => { setDrafts(list); setError(""); }, () => setError(t("composer.draftsError")));
  useEffect(() => { void refresh(); }, []);

  async function run(id: string, action: () => Promise<void>, failure: "composer.draftDeleteError" | "composer.draftOpenError", close = false) {
    setWorking(id);
    setError("");
    try {
      await action();
      if (close) onClose();
      else await refresh();
    } catch {
      setError(t(failure));
    } finally {
      setWorking("");
      setConfirm("");
    }
  }

  const locked = !!working;
  return (
    <Modal className="message-schedule post-drafts" aria-labelledby={titleId} data-component="PostDrafts"
      onClose={() => { if (!locked) onClose(); }}>
      <h2 id={titleId}>{t("composer.draftsTitle")}</h2>
      <p className="post-drafts-note">{t(synced ? "composer.draftsSynced" : "composer.draftsLocal")}</p>
      {drafts === null && !error && <p role="status">{t("composer.draftsLoading")}</p>}
      {drafts && (drafts.length ? <ul>
        {drafts.map((draft) => {
          const excerpt = draftExcerpt(draft) || t("composer.draftUntitled");
          const open = draft.id === current;
          return (
            <li key={draft.id} data-draft={draft.id} data-current={open || undefined}>
              <p className="post-drafts-excerpt">{excerpt}</p>
              <small>
                {[
                  draft.updatedAt ? formatRelative(draft.updatedAt) : "",
                  draft.media ? t("composer.draftMedia", { count: draft.media }) : "",
                  draft.audio ? t("composer.draftAudio") : "",
                  draft.poll ? t("composer.draftPoll") : "",
                ].filter(Boolean).join(" · ")}
              </small>
              <div className="message-schedule-actions">
                {confirm === draft.id ? <>
                  <button className="button outline" type="button" disabled={locked} onClick={() => setConfirm("")}>{t("common.cancel")}</button>
                  <button className="button outline" type="button" disabled={locked}
                    onClick={() => void run(draft.id, () => onDelete(draft.id), "composer.draftDeleteError")}>{t("composer.draftDeleteConfirm")}</button>
                </> : <>
                  {open ? <span className="post-drafts-current">{t("composer.draftCurrent")}</span>
                    : <button className="button outline" type="button" disabled={locked || busy}
                      onClick={() => void run(draft.id, () => onOpen(draft.id), "composer.draftOpenError", true)}>{t("composer.draftOpen")}</button>}
                  <button className="button outline" type="button" disabled={locked}
                    aria-label={t("composer.draftDeleteA11y", { excerpt })}
                    onClick={() => setConfirm(draft.id)}>{t("composer.draftDelete")}</button>
                </>}
              </div>
            </li>
          );
        })}
      </ul> : <p>{t("composer.draftsEmpty")}</p>)}
      {busy && <p className="composer-status" role="status">{t("composer.draftWaitUploads")}</p>}
      {error && <p className="composer-error" role="alert">{error}</p>}
      <div className="message-schedule-actions">
        <button type="button" className="button outline" disabled={locked} onClick={onClose}>{t("common.close")}</button>
        {canStartNew && <button type="button" className="button primary" disabled={locked || busy}
          onClick={() => void run("new", onNew, "composer.draftOpenError", true)}>{t("composer.draftNew")}</button>}
      </div>
    </Modal>
  );
}
