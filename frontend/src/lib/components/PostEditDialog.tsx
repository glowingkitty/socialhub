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
import PlaceChooser from "./PlaceChooser";
import { placeFromChoice } from "#lib/met-place";
import { REFINED } from "#lib/refined";
import StatementOfReasons from "./StatementOfReasons";
import "./ReportDialog.css";
import "./PostEditDialog.css";
import { t } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";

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
      setError(/post_edit_window_expired/.test(message) ? t("posts.editWindowExpired")
        : /post_edit_engagement_locked/.test(message) ? t("posts.editEngagementLocked")
        : /post_edit_changes_meaning/.test(message) ? t("posts.editChangesMeaning")
        : /moderation_unavailable|post_edit_meaning_unavailable|503/.test(message) ? t("posts.editUnavailable")
        : /rate_limited|429/.test(message) ? t("posts.editRateLimited")
        : /account_suspended/.test(message) ? t("posts.editSuspended")
        : t("posts.editError"));
    } finally {
      setSaving(false);
    }
  }

  return (
    <Modal className="report-dialog post-edit-dialog" aria-label={t("posts.editTitle")} onClose={onClose} data-component="ReportDialog">
      <form method="dialog" data-component="PostEditDialog" onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <h2>{t("posts.editTitle")}</h2>
        <label htmlFor={id} className="sr-only">{t("posts.editTextLabel")}</label>
        <textarea id={id} rows={4} value={text} readOnly={saving} aria-invalid={characters > POST_TEXT_LIMIT || undefined}
          onChange={(event) => { setText(event.currentTarget.value); setOutcome(null); }} />
        {characters > POST_TEXT_LIMIT - 200 ? <p className="post-edit-count" aria-live="polite">{t("posts.editCount", { count: formatNumber(characters), limit: formatNumber(POST_TEXT_LIMIT) })}</p> : null}
        <div className="post-edit-place" role="group" aria-label={t("posts.editPlaceGroup")}>
          {location ? <span className="post-edit-place-label">{location.label}</span> : <span className="post-edit-place-label muted">{t("posts.editNoPlace")}</span>}
          <button type="button" className="button" disabled={saving} aria-expanded={picking} onClick={() => setPicking(!picking)}>{t(location ? "posts.editChangePlace" : "posts.editAddPlace")}</button>
          {location ? <button type="button" className="button" disabled={saving} onClick={() => { setLocation(null); setPlace(null); setPicking(false); }}>{t("posts.editRemovePlace")}</button> : null}
        </div>
        {picking && !REFINED ? <PlacePicker purpose="post" value={place} onChange={(next) => void choose(next)}
          gatherings={gatheringPlaces([...demo.events, ...demo.spaces])}
          fallback={post.location ? { latitude: post.location.latitude, longitude: post.location.longitude } : undefined} /> : null}
        {isPublic ? <p className="report-disclosure">{t("posts.editDisclosurePublic")}</p>
          : <p className="report-disclosure">{t("posts.editDisclosurePrivate")}</p>}
        {saving && isPublic ? <p className="post-edit-status" role="status">{t("posts.checking")}</p> : null}
        {outcome && !outcome.applied && outcome.status === "held" ? <p className="post-edit-status" role="status">{t("posts.editHeld")}</p> : null}
        {outcome && !outcome.applied && outcome.status !== "held" && outcome.statement ? (
          <div className="post-edit-blocked" role="alert">
            <StatementOfReasons statement={outcome.statement} noun="edit" onAppeal={onAppeal} />
          </div>
        ) : null}
        {outcome && !outcome.applied && outcome.status !== "held" && !outcome.statement ? <p className="report-error" role="alert">{t("posts.editNotPublished")}</p> : null}
        {error ? <p className="report-error" role="alert">{error}</p> : null}
        <div className="report-actions">
          <button type="button" className="button" onClick={onClose} disabled={saving}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={saving || !changed || empty || characters > POST_TEXT_LIMIT}>{saving ? t(isPublic ? "posts.checking" : "posts.saving") : t("common.save")}</button>
        </div>
      </form>
      {REFINED ? <PlaceChooser open={picking} purpose="post" allow={["event", "space", "place", "map"]} onClose={() => setPicking(false)}
        onPick={(choice) => void choose(placeFromChoice(choice))} /> : null}
    </Modal>
  );
}
