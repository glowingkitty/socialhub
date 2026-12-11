/**
 * Edit one's own post (docs/specs/posting.md "Editing"): the text and the place, with the
 * composer's place picker; media stay. A public edit is checked before anyone sees it:
 * "Checking…", then either saved, or blocked (the previous version stays, with the statement of
 * reasons) or held for review. Native: PostEditSheet.swift.
 */
import { useId, useState } from "react";
import Modal from "#lib/Modal";
import type { EditResult } from "#lib/backend/types";
import type { MeetingPlace, Post, PostLocation } from "#lib/types";
import { POST_TEXT_LIMIT } from "#lib/post-media-limits";
import { exactLocation } from "#lib/post-location";
import { nameSpot } from "#lib/post-place-name";
import { gatheringPlaces } from "#lib/gathering-geo";
import { demo } from "#lib/demo";
import PlacePicker from "./PlacePicker";
import StatementOfReasons from "./StatementOfReasons";
import "./ReportDialog.css";
import "./PostEditDialog.css";

interface Props {
  post: Post;
  /** Saves the change; resolves with the outcome (blocked and held keep the previous version). */
  onSave: (changes: { text?: string; location?: PostLocation | null }) => Promise<EditResult>;
  onAppeal?: () => Promise<void>;
  onClose: () => void;
  /** Previews: start with this outcome shown. */
  outcome?: EditResult;
}

export default function PostEditDialog({ post, onSave, onAppeal, onClose, outcome: initial }: Props) {
  const id = useId();
  const [text, setText] = useState(post.text);
  const [location, setLocation] = useState<PostLocation | null>(post.location ?? null);
  const [picking, setPicking] = useState(false);
  const [place, setPlace] = useState<MeetingPlace | null>(null);
  const [saving, setSaving] = useState(false);
  const [outcome, setOutcome] = useState<EditResult | null>(initial ?? null);
  const [error, setError] = useState("");
  const isPublic = post.audience === "public";
  const characters = [...text].length;
  const changed = text.trim() !== post.text || JSON.stringify(location) !== JSON.stringify(post.location ?? null);
  const empty = !text.trim() && !post.image && !post.video;

  async function choose(next: MeetingPlace | null) {
    setPlace(next);
    if (!next) return;
    if (next.source !== "here") {
      const exact = exactLocation(next);
      if (exact) setLocation(exact);
      return;
    }
    const name = await nameSpot({ latitude: next.latitude!, longitude: next.longitude! });
    const exact = exactLocation(next, name);
    if (exact) setLocation(exact);
  }

  async function save() {
    if (saving || !changed || empty || characters > POST_TEXT_LIMIT) return;
    setSaving(true);
    setError("");
    setOutcome(null);
    try {
      const changes: { text?: string; location?: PostLocation | null } = {};
      if (text.trim() !== post.text) changes.text = text.trim();
      if (JSON.stringify(location) !== JSON.stringify(post.location ?? null)) changes.location = location;
      const result = await onSave(changes);
      if (result.applied) onClose();
      else setOutcome(result);
    } catch (failure) {
      const message = String((failure as Error)?.message ?? failure);
      setError(/post_edit_window_expired/.test(message) ? "Posts can only be edited for 12 hours."
        : /post_edit_engagement_locked/.test(message) ? "Editing closes after 5 likes or 3 comments."
        : /post_edit_changes_meaning/.test(message) ? "Public edits must keep the original meaning."
        : /moderation_unavailable|post_edit_meaning_unavailable|503/.test(message) ? "Your edit couldn’t be checked right now. Nothing changed. Try again later."
        : /rate_limited|429/.test(message) ? "You’re editing a lot right now. Try again in a few minutes."
        : /account_suspended/.test(message) ? "Your account is suspended, so you can’t edit posts right now."
        : "Couldn’t save your edit. Try again.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal className="report-dialog post-edit-dialog" aria-label="Edit post" onClose={onClose} data-component="ReportDialog">
      <form method="dialog" data-component="PostEditDialog" onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <h2>Edit post</h2>
        <label htmlFor={id} className="sr-only">Post text</label>
        <textarea id={id} rows={4} value={text} readOnly={saving} aria-invalid={characters > POST_TEXT_LIMIT || undefined}
          onChange={(event) => { setText(event.currentTarget.value); setOutcome(null); }} />
        {characters > POST_TEXT_LIMIT - 200 ? <p className="post-edit-count" aria-live="polite">{characters.toLocaleString("en")} / {POST_TEXT_LIMIT.toLocaleString("en")}</p> : null}
        <div className="post-edit-place" role="group" aria-label="Place">
          {location ? <span className="post-edit-place-label">{location.label}</span> : <span className="post-edit-place-label muted">No place</span>}
          <button type="button" className="button" disabled={saving} aria-expanded={picking} onClick={() => setPicking(!picking)}>{location ? "Change place" : "Add place"}</button>
          {location ? <button type="button" className="button" disabled={saving} onClick={() => { setLocation(null); setPlace(null); setPicking(false); }}>Remove place</button> : null}
        </div>
        {picking ? <PlacePicker purpose="post" value={place} onChange={(next) => void choose(next)}
          gatherings={gatheringPlaces([...demo.events, ...demo.spaces])}
          fallback={post.location ? { latitude: post.location.latitude, longitude: post.location.longitude } : undefined} /> : null}
        {isPublic ? <p className="report-disclosure">Photos and videos stay as they are. Public edits are checked before anyone sees them.</p>
          : <p className="report-disclosure">Photos and videos stay as they are. Your post shows an “edited” mark.</p>}
        {saving && isPublic ? <p className="post-edit-status" role="status">Checking…</p> : null}
        {outcome && !outcome.applied && outcome.status === "held" ? <p className="post-edit-status" role="status">Waiting for review. Your post shows the previous version until a person has looked at it.</p> : null}
        {outcome && !outcome.applied && outcome.status !== "held" && outcome.statement ? (
          <div className="post-edit-blocked" role="alert">
            <StatementOfReasons statement={outcome.statement} noun="edit" onAppeal={onAppeal} />
          </div>
        ) : null}
        {outcome && !outcome.applied && outcome.status !== "held" && !outcome.statement ? <p className="report-error" role="alert">Your edit wasn’t published. Your post shows the previous version.</p> : null}
        {error ? <p className="report-error" role="alert">{error}</p> : null}
        <div className="report-actions">
          <button type="button" className="button" onClick={onClose} disabled={saving}>Cancel</button>
          <button type="submit" className="button primary" disabled={saving || !changed || empty || characters > POST_TEXT_LIMIT}>{saving ? (isPublic ? "Checking…" : "Saving…") : "Save"}</button>
        </div>
      </form>
    </Modal>
  );
}
