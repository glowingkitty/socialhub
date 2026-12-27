import { refusedInLockdown } from "#lib/lockdown";
import { useState } from "react";
import AudienceIcon from "./AudienceIcon";
import Modal from "#lib/Modal";
import type { Post } from "#lib/types";
import type { PublishResult } from "#lib/backend/types";
import "./ReportDialog.css";
import { t } from "#lib/i18n";
import type { PlainKey } from "#lib/moderation-copy";

type Audience = Post["audience"];

export const AUDIENCE_CHOICES: [Audience, PlainKey, PlainKey][] = [
  ["public", "posts.audiencePublic", "posts.audiencePublicHint"],
  ["met", "posts.audienceMet", "posts.audienceMetHint"],
  ["close", "posts.audienceClose", "posts.audienceCloseHint"],
];

/** What the author is told before changing who can see a post. */
export function audienceChangeNote(from: Audience, to: Audience): string {
  if (to === "public") return t("posts.audienceNoteToPublic");
  if (from === "public") return t(to === "close" ? "posts.audienceNotePublicToClose" : "posts.audienceNotePublicToMet");
  return t(to === "close" ? "posts.audienceNoteToClose" : "posts.audienceNoteToMet");
}

/** The sentence after a change (or why it didn’t happen). */
export function audienceChangeResult(result: PublishResult, to: Audience): string {
  if (result.status === "blocked") return result.reason != null ? t("posts.audienceBlockedReason", { reason: result.reason }) : t("posts.audienceBlocked");
  if (result.status === "held" || result.status === "pending_moderation") return t("posts.audienceHeld");
  return t(to === "public" ? "posts.audienceNowPublic" : to === "close" ? "posts.audienceNowClose" : "posts.audienceNowMet");
}

interface Props {
  post: Post;
  onChange: (audience: Audience) => Promise<void>;
  onClose: () => void;
}

/** Change who can see one's own post, in any direction (docs/specs/posting.md). */
export default function PostAudienceDialog({ post, onChange, onClose }: Props) {
  const [choice, setChoice] = useState<Audience>(post.audience);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const changed = choice !== post.audience;
  return (
    <Modal className="report-dialog" aria-label={t("posts.audienceDialogLabel")} onClose={onClose} data-component="ReportDialog">
      <form method="dialog" data-component="PostAudienceDialog" onSubmit={async (event) => {
        event.preventDefault();
        const form = event.currentTarget;
        if (!changed || saving) return;
        if (choice === "public" && refusedInLockdown("post", () => form.requestSubmit())) return;
        setSaving(true);
        setError("");
        try {
          await onChange(choice);
          onClose();
        } catch (failure) {
          const message = (failure as Error)?.message ?? "";
          setError(t(message.includes("503") ? "posts.audienceErrorUnavailable"
            : message.includes("429") ? "posts.audienceErrorRate"
              : message.includes("quota") ? "posts.audienceErrorQuota" : "posts.audienceErrorGeneric"));
          setSaving(false);
        }
      }}>
        <h2>{t("posts.audienceDialogTitle")}</h2>
        <fieldset>
          <legend className="sr-only">{t("posts.audienceLegend")}</legend>
          {AUDIENCE_CHOICES.map(([value, label, hint]) => (
            <label key={value} className="report-reason audience-choice">
              <input type="radio" name="audience" value={value} checked={choice === value} onChange={() => setChoice(value)} />
              <span><strong><AudienceIcon kind={value} size={16} /> {t(label)}</strong><br /><small>{t(hint)}</small></span>
            </label>
          ))}
        </fieldset>
        {changed ? <p className="report-disclosure" role="note">{audienceChangeNote(post.audience, choice)}</p> : null}
        {error && <p className="report-error" role="alert">{error}</p>}
        <div className="report-actions">
          <button type="button" className="button" onClick={onClose} disabled={saving}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={!changed || saving}>{t(saving ? (choice === "public" ? "posts.checking" : "posts.saving") : "posts.change")}</button>
        </div>
      </form>
    </Modal>
  );
}
