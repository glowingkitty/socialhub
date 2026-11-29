import { useId, useState, type FormEvent } from "react";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import type { ItemMedia, PublishProgress } from "#lib/backend/types";
import { notify } from "#lib/demo";
import type { ItemAudience, Project, ProjectBody } from "#lib/types";
import type { OwnInterest } from "#lib/interests";
import { PROJECT_AUDIENCES, itemError, validHttps } from "#lib/gatherings";
import { MAX_POST_IMAGES } from "#lib/demo-post-media";
import InterestPicker from "./InterestPicker";
import ItemMediaField from "./ItemMediaField";
import "./ItemComposer.css";

interface Props {
  project?: Project;
  onClose: () => void;
  onSaved?: (id: string) => void;
  preview?: { audience?: ItemAudience; error?: string };
}

/**
 * Create or edit a project: title, description, photos and videos (prepared on this device like
 * posts), optional links and who sees it (everyone, people you've met, close friends).
 */
export default function ProjectComposer({ project, onClose, onSaved, preview }: Props) {
  const id = useId();
  const body = project?.body;
  const [title, setTitle] = useState(body?.title ?? project?.title ?? "");
  const [text, setText] = useState(body?.text ?? project?.description ?? "");
  const [links, setLinks] = useState<{ url: string; label: string }[]>((body?.links ?? []).map((l) => ({ url: l.url, label: l.label ?? "" })));
  const [audience, setAudience] = useState<ItemAudience>(preview?.audience ?? project?.audience ?? "public");
  const [media, setMedia] = useState<ItemMedia[]>(Array.from({ length: project?.mediaCount ?? 0 }, (_, keep) => ({ keep })));
  const [interests, setInterests] = useState<OwnInterest[]>(() =>
    (body?.interests ?? project?.interests ?? []).map((key) => ({ key, visibility: "public" as const })));
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(false);
  const [progress, setProgress] = useState<PublishProgress | null>(null);
  const [error, setError] = useState(preview?.error ?? "");
  const editing = !!project;

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (saving || busy || preview) return;
    setError("");
    const kept = links.filter((l) => l.url.trim());
    if (kept.some((l) => !validHttps(l.url))) return setError(itemError("invalid_link"));
    const draft: ProjectBody = {
      title: title.trim(), text: text.trim(),
      ...(kept.length ? { links: kept.map((l) => ({ url: l.url.trim(), ...(l.label.trim() ? { label: l.label.trim() } : {}) })) } : {}),
      ...(interests.length ? { interests: interests.map((item) => item.key) } : {}),
    };
    setSaving(true);
    try {
      const result = await backend().projects!.save({ body: draft, audience, media, id: project?.id }, setProgress);
      if (result.status === "blocked") {
        setError(`This project wasn’t published: ${result.reason ?? "it breaks the community guidelines."}`);
        return;
      }
      notify(result.status === "held" ? "Your project is waiting for a person to review it." : editing ? "Project updated." : "Project created.");
      onSaved?.(result.id);
      onClose();
    } catch (failure) {
      setError(itemError(failure));
    } finally {
      setSaving(false);
      setProgress(null);
    }
  }

  return (
    <Modal className="item-composer" aria-label={editing ? "Edit project" : "Create project"} onClose={onClose} data-component="ProjectComposer">
      <form onSubmit={submit} aria-label={editing ? "Edit project" : "Create project"} noValidate>
        <header className="item-composer-header">
          <h2>{editing ? "Edit project" : "Share what you’re making"}</h2>
          <button type="button" className="item-composer-close" aria-label="Close" onClick={onClose}>×</button>
        </header>
        <label>Project name
          <input required maxLength={200} value={title} onChange={(e) => setTitle(e.currentTarget.value)} />
        </label>
        <label>Description
          <textarea maxLength={4000} rows={4} value={text} onChange={(e) => setText(e.currentTarget.value)} />
        </label>
        <ItemMediaField max={Math.min(10, MAX_POST_IMAGES)} value={media} onChange={setMedia} itemId={project?.id} label="Add photos or videos" disabled={saving} preview={!!preview} onBusy={setBusy} />
        <fieldset className="item-links">
          <legend>Links (optional)</legend>
          {links.map((link, index) => (
            <div key={index} className="item-link-row">
              <label>Link {index + 1}<input type="url" inputMode="url" placeholder="https://" value={link.url}
                onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, url: e.currentTarget.value } : l)))} /></label>
              <label>Label<input maxLength={80} value={link.label}
                onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, label: e.currentTarget.value } : l)))} /></label>
              <button type="button" className="button" aria-label={`Remove link ${index + 1}`} onClick={() => setLinks(links.filter((_, i) => i !== index))}>×</button>
            </div>
          ))}
          {links.length < 5 ? <button type="button" className="button outline" onClick={() => setLinks([...links, { url: "", label: "" }])}>Add a link</button> : null}
        </fieldset>
        <fieldset className="item-interests">
          <legend>Interests (optional)</legend>
          <InterestPicker mode="gathering" value={interests} onChange={setInterests} />
        </fieldset>
        <fieldset className="item-audience">
          <legend>Who can see it</legend>
          {PROJECT_AUDIENCES.map(([value, label, hint]) => (
            <label key={value} className="item-audience-option">
              <input type="radio" name={`${id}-audience`} value={value} checked={audience === value} disabled={editing && audience !== value}
                onChange={() => setAudience(value)} />
              <span><strong>{isAudienceKind(value) ? <AudienceIcon kind={value} size={16} /> : null} {label}</strong><small>{hint}</small></span>
            </label>
          ))}
        </fieldset>
        {progress ? <p className="item-status" role="status">{progress.stage === "checking" ? "Checking against the community guidelines…" : progress.stage === "uploading" ? "Uploading…" : "Saving your project…"}</p> : null}
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="item-composer-actions">
          <button type="button" className="button" onClick={onClose} disabled={saving}>Cancel</button>
          <button type="submit" className="button primary" disabled={saving || busy || !title.trim()}>
            {saving ? "Saving…" : editing ? "Save changes" : "Create project"}
          </button>
        </footer>
      </form>
    </Modal>
  );
}
