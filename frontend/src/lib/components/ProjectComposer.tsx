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
import { t, useLanguage } from "#lib/i18n";

const URL_PLACEHOLDER = "https://"; // i18n-ignore: URL scheme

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
  useLanguage();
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
        setError(result.reason ? t("events.projectBlockedReason", { reason: result.reason }) : t("events.projectBlocked"));
        return;
      }
      notify(result.status === "held" ? t("events.projectHeld") : editing ? t("events.projectUpdated") : t("events.projectCreated"));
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
    <Modal className="item-composer" aria-label={editing ? t("events.editProject") : t("events.createProject")} onClose={onClose} data-component="ProjectComposer">
      <form onSubmit={submit} aria-label={editing ? t("events.editProject") : t("events.createProject")} noValidate>
        <header className="item-composer-header">
          <h2>{editing ? t("events.editProject") : t("events.projectComposerHeading")}</h2>
          <button type="button" className="item-composer-close" aria-label={t("common.close")} onClick={onClose}>×</button>
        </header>
        <label>{t("events.projectName")}
          <input required maxLength={200} value={title} onChange={(e) => setTitle(e.currentTarget.value)} />
        </label>
        <label>{t("events.fieldDescription")}
          <textarea maxLength={4000} rows={4} value={text} onChange={(e) => setText(e.currentTarget.value)} />
        </label>
        <ItemMediaField max={Math.min(10, MAX_POST_IMAGES)} value={media} onChange={setMedia} itemId={project?.id} label={t("events.addPhotosVideos")} disabled={saving} preview={!!preview} onBusy={setBusy} />
        <fieldset className="item-links">
          <legend>{t("events.linksOptional")}</legend>
          {links.map((link, index) => (
            <div key={index} className="item-link-row">
              <label>{t("events.linkNumber", { number: index + 1 })}<input type="url" inputMode="url" placeholder={URL_PLACEHOLDER} value={link.url}
                onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, url: e.currentTarget.value } : l)))} /></label>
              <label>{t("events.linkLabel")}<input maxLength={80} value={link.label}
                onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, label: e.currentTarget.value } : l)))} /></label>
              <button type="button" className="button" aria-label={t("events.removeLink", { number: index + 1 })} onClick={() => setLinks(links.filter((_, i) => i !== index))}>×</button>
            </div>
          ))}
          {links.length < 5 ? <button type="button" className="button outline" onClick={() => setLinks([...links, { url: "", label: "" }])}>{t("events.addLink")}</button> : null}
        </fieldset>
        <fieldset className="item-interests">
          <legend>{t("events.interestsOptional")}</legend>
          <InterestPicker mode="gathering" value={interests} onChange={setInterests} />
        </fieldset>
        <fieldset className="item-audience">
          <legend>{t("events.whoCanSee")}</legend>
          {PROJECT_AUDIENCES.map(([value, label, hint]) => (
            <label key={value} className="item-audience-option">
              <input type="radio" name={`${id}-audience`} value={value} checked={audience === value} disabled={editing && audience !== value}
                onChange={() => setAudience(value)} />
              <span><strong>{isAudienceKind(value) ? <AudienceIcon kind={value} size={16} /> : null} {t(label)}</strong><small>{t(hint)}</small></span>
            </label>
          ))}
        </fieldset>
        {progress ? <p className="item-status" role="status">{progress.stage === "checking" ? t("events.progressChecking") : progress.stage === "uploading" ? t("events.progressUploading") : t("events.progressSavingProject")}</p> : null}
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="item-composer-actions">
          <button type="button" className="button" onClick={onClose} disabled={saving}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={saving || busy || !title.trim()}>
            {saving ? t("events.saving") : editing ? t("events.saveChanges") : t("events.createProject")}
          </button>
        </footer>
      </form>
    </Modal>
  );
}
