import { useId, useState, type FormEvent } from "react";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import type { ItemMedia, PublishProgress } from "#lib/backend/types";
import { notify } from "#lib/demo";
import type { ItemAudience, Project, ProjectBody } from "#lib/types";
import { PROJECT_AUDIENCES, fromRfc3339, itemError, toRfc3339, validHttps } from "#lib/gatherings";
import { MAX_POST_IMAGES } from "#lib/demo-post-media";
import TagEditor, { useTags } from "./TagEditor";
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
  const [step, setStep] = useState(0);
  const body = project?.body;
  const [title, setTitle] = useState(body?.title ?? project?.title ?? "");
  const [text, setText] = useState(body?.text ?? project?.description ?? "");
  const localStart = fromRfc3339(body?.starts_at);
  const [start, setStart] = useState(localStart.date ? `${localStart.date}T${localStart.time}` : "");
  const [place, setPlace] = useState(body?.location ?? "");
  const [links, setLinks] = useState<{ url: string; label: string }[]>((body?.links ?? []).map((l) => ({ url: l.url, label: l.label ?? "" })));
  const [audience, setAudience] = useState<ItemAudience>(preview?.audience ?? project?.audience ?? "public");
  const [media, setMedia] = useState<ItemMedia[]>(Array.from({ length: project?.mediaCount ?? 0 }, (_, keep) => ({ keep })));
  const tags = useTags(body?.interests ?? project?.interests ?? [], title, text);
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(false);
  const [progress, setProgress] = useState<PublishProgress | null>(null);
  const [error, setError] = useState(preview?.error ?? "");
  const editing = !!project;

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!title.trim() || saving || busy) return;
    setError("");
    const [day, time] = start.split("T");
    const startsAt = start ? toRfc3339(day, time) : "";
    if (start && !startsAt) return setError("Enter a valid date and time.");
    if (!editing && step === 0) { setStep(1); return; }
    const kept = links.filter((l) => l.url.trim());
    if (kept.some((l) => !validHttps(l.url))) return setError(itemError("invalid_link"));
    if (!editing && step === 1) { setStep(2); return; }
    if (preview) return;
    const draft: ProjectBody = {
      ...(startsAt ? { starts_at: startsAt } : {}),
      ...(place.trim() ? { location: place.trim() } : {}),
      title: title.trim(), text: text.trim(),
      ...(kept.length ? { links: kept.map((l) => ({ url: l.url.trim(), ...(l.label.trim() ? { label: l.label.trim() } : {}) })) } : {}),
      ...(tags.tags.length ? { interests: tags.tags } : {}),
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
    <Modal className={editing ? "item-composer" : "item-composer item-compose-sheet"} aria-label={editing ? "Edit project" : "Create project"} onClose={onClose} data-component="ProjectComposer">
      <form onSubmit={submit} aria-label={editing ? "Edit project" : "Create project"} noValidate>
        <header className="item-composer-header">
          <h2>{editing ? "Edit project" : "Share what you’re making"}</h2>
          <button type="button" className="item-composer-close" aria-label="Close" onClick={onClose}>×</button>
        </header>
        {!editing && <progress className="item-compose-progress" aria-label="Creation progress" max={3} value={step + 1} />}
        <div className="item-compose-step" hidden={!editing && step !== 0}>
          <label>Project name
            <input required maxLength={200} value={title} onChange={(e) => setTitle(e.currentTarget.value)} />
          </label>
          <label>Description
            <textarea maxLength={4000} rows={4} value={text} onChange={(e) => setText(e.currentTarget.value)} />
          </label>
          <label>Date and time (optional)<input type="datetime-local" value={start} onChange={(event) => setStart(event.currentTarget.value)} /></label>
          <label>Place (optional)<input maxLength={300} value={place} onChange={(event) => setPlace(event.currentTarget.value)} /></label>
        </div>
        <div className="item-compose-step" hidden={!editing && step !== 1}>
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
          <TagEditor {...tags} />
        </div>
        <div className="item-compose-step" hidden={!editing && step !== 2}>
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
        </div>
        {progress ? <p className="item-status" role="status">{progress.stage === "checking" ? "Checking against the community guidelines…" : progress.stage === "uploading" ? "Uploading…" : "Saving your project…"}</p> : null}
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="item-composer-actions">
          <button type="button" className="button" onClick={!editing && step > 0 ? () => { setError(""); setStep(step - 1); } : onClose} disabled={saving}>
            {!editing && step > 0 ? "Back" : "Cancel"}
          </button>
          <button type="submit" className="button primary" disabled={saving || busy || !title.trim()}>
            {!editing && step < 2 ? "Continue" : saving ? "Saving…" : editing ? "Save changes" : "Create project"}
          </button>
        </footer>
      </form>
    </Modal>
  );
}
