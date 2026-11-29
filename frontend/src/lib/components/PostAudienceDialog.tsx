import { useState } from "react";
import AudienceIcon from "./AudienceIcon";
import Modal from "#lib/Modal";
import type { Post } from "#lib/types";
import type { PublishResult } from "#lib/backend/types";
import "./ReportDialog.css";

type Audience = Post["audience"];

export const AUDIENCE_CHOICES: [Audience, string, string][] = [
  ["public", "Public", "Anyone can see it, also without an account."],
  ["met", "People you’ve met", "End-to-end encrypted for the people you’ve met."],
  ["close", "Close friends", "End-to-end encrypted for your close friends only."],
];

/** What the author is told before changing who can see a post. */
export function audienceChangeNote(from: Audience, to: Audience): string {
  const seen = "People who could see it before may already have seen it or kept a copy.";
  if (to === "public") return `${seen} Once it’s public, anyone can see it, also without an account.`;
  if (from === "public") return `${seen} From now on only ${to === "close" ? "your close friends" : "the people you’ve met"} can see it; the public copy is removed.`;
  return `${seen} From now on only ${to === "close" ? "your close friends" : "the people you’ve met"} can see it.`;
}

/** The sentence after a change (or why it didn’t happen). */
export function audienceChangeResult(result: PublishResult, to: Audience): string {
  if (result.status === "blocked") return `It stays as it was: ${result.reason ?? "it breaks the community guidelines."}`;
  if (result.status === "held" || result.status === "pending_moderation") return "It’s public once a person has reviewed it. Until then only you can see it.";
  return to === "public" ? "Your post is public now." : to === "close" ? "Only your close friends can see your post now." : "Only people you’ve met can see your post now.";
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
    <Modal className="report-dialog" aria-label="Who can see this post" onClose={onClose} data-component="ReportDialog">
      <form method="dialog" data-component="PostAudienceDialog" onSubmit={async (event) => {
        event.preventDefault();
        if (!changed || saving) return;
        setSaving(true);
        setError("");
        try {
          await onChange(choice);
          onClose();
        } catch (failure) {
          const message = (failure as Error)?.message ?? "";
          setError(message.includes("503") ? "The check isn’t available right now. Try again in a few minutes."
            : message.includes("429") ? "You changed posts often recently. Try again later."
              : message.includes("quota") ? "You’ve reached this month’s public posts." : "Couldn’t change who can see it. Try again.");
          setSaving(false);
        }
      }}>
        <h2>Who can see this post?</h2>
        <fieldset>
          <legend className="sr-only">Audience</legend>
          {AUDIENCE_CHOICES.map(([value, label, hint]) => (
            <label key={value} className="report-reason audience-choice">
              <input type="radio" name="audience" value={value} checked={choice === value} onChange={() => setChoice(value)} />
              <span><strong><AudienceIcon kind={value} size={16} /> {label}</strong><br /><small>{hint}</small></span>
            </label>
          ))}
        </fieldset>
        {changed ? <p className="report-disclosure" role="note">{audienceChangeNote(post.audience, choice)}</p> : null}
        {error && <p className="report-error" role="alert">{error}</p>}
        <div className="report-actions">
          <button type="button" className="button" onClick={onClose} disabled={saving}>Cancel</button>
          <button type="submit" className="button primary" disabled={!changed || saving}>{saving ? (choice === "public" ? "Checking…" : "Saving…") : "Change"}</button>
        </div>
      </form>
    </Modal>
  );
}
