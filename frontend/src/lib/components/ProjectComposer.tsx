import { publishes, upgradeFromError } from "#lib/upgrade";
import { LiveUpgradeSheet } from "./UpgradeSheet";
import BottomSheet from "./BottomSheet";
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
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
import "./ProjectOpen.css";
import { REFINED } from "#lib/refined";
import { projectCover, useCoverTint } from "#lib/project-look";
import { postMedia } from "#lib/demo-post-store";
import { pictureType } from "#lib/type-pictures";
import type { Post } from "#lib/types";
import { MainButton } from "./ActionRow";
import Lucide, { type LucideName } from "./Lucide";
import ReachIcon from "./ReachIcon";
import RoundButton from "./RoundButton";
import TypePicture from "./TypePicture";
import { t, useLanguage } from "#lib/i18n";

const URL_PLACEHOLDER = "https://"; // i18n-ignore: URL scheme

type Panel = "media" | "links" | "tags" | "date" | "place";

/** The picture on top of the form: the first one chosen or kept, else what the project has. */
function useFormCover(media: ItemMedia[], project?: Project): string | undefined {
  const first = media[0];
  const [chosen, setChosen] = useState<string>();
  const file = first && !("keep" in first) ? first.thumbnail : undefined;
  useEffect(() => {
    if (!file) return setChosen(undefined);
    const url = URL.createObjectURL(file);
    setChosen(url);
    return () => URL.revokeObjectURL(url);
  }, [file]);
  if (file) return chosen;
  if (first && "keep" in first && project) {
    const kept = postMedia({ id: project.id } as Post)[first.keep];
    return kept?.feed || kept?.thumbnail || undefined;
  }
  return project && !project.mediaCount ? projectCover(project) : undefined;
}

interface Props {
  project?: Project;
  onClose: () => void;
  onSaved?: (id: string) => void;
  /** Refined design: deleting starts in the form. */
  onDelete?: () => void;
  preview?: { audience?: ItemAudience; error?: string };
}

/**
 * Create or edit a project: title, description, photos and videos (prepared on this device like
 * posts), optional links and who sees it (everyone, people you've met, close friends).
 */
/**
 * A Free account can't create projects (docs/specs/subscriptions.md): the upgrade sheet opens
 * instead of the form. Decided once when it opens; editing stays open to everyone.
 */
export default function ProjectComposer(props: Props) {
  const [upgrade] = useState(() => !props.project && !props.preview && !publishes());
  if (upgrade) return <LiveUpgradeSheet request={{ kind: "plan", reason: "project" }} onClose={props.onClose} />;
  return <ProjectComposerForm {...props} />;
}

function ProjectComposerForm({ project, onClose, onSaved, onDelete, preview }: Props) {
  useLanguage();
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
  /** Set at once, before the button is drawn as disabled: a second tap never sends a second project. */
  const sending = useRef(false);
  const [progress, setProgress] = useState<PublishProgress | null>(null);
  const [error, setError] = useState(preview?.error ?? "");
  const editing = !!project;
  const [panel, setPanel] = useState<Panel | null>(null);
  const cover = useFormCover(media, project);
  const tint = useCoverTint(cover, tags.tags);
  const form = useRef<HTMLFormElement>(null);

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!title.trim() || saving || sending.current || busy) return;
    setError("");
    const [day, time] = start.split("T");
    const startsAt = start ? toRfc3339(day, time) : "";
    if (start && !startsAt) { setPanel("date"); return setError(t("events.projectDateInvalid")); }
    if (!editing && !REFINED && step === 0) { setStep(1); return; }
    const kept = links.filter((l) => l.url.trim());
    if (kept.some((l) => !validHttps(l.url))) { setPanel("links"); return setError(itemError("invalid_link")); }
    if (!editing && !REFINED && step === 1) { setStep(2); return; }
    if (preview) return;
    const draft: ProjectBody = {
      ...(startsAt ? { starts_at: startsAt } : {}),
      ...(place.trim() ? { location: place.trim() } : {}),
      title: title.trim(), text: text.trim(),
      ...(kept.length ? { links: kept.map((l) => ({ url: l.url.trim(), ...(l.label.trim() ? { label: l.label.trim() } : {}) })) } : {}),
      ...(tags.tags.length ? { interests: tags.tags } : {}),
    };
    sending.current = true;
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
      // 402 plan_required: the upgrade sheet opens over the form; the draft stays.
      if (upgradeFromError(failure, "project")) return;
      setError(itemError(failure));
    } finally {
      sending.current = false;
      setSaving(false);
      setProgress(null);
    }
  }

  if (REFINED) {
    const status = progress ? progress.stage === "checking" ? t("events.progressChecking") : progress.stage === "uploading" ? t("events.progressUploading") : t("events.progressSavingProject") : "";
    const heading = editing ? t("events.editProject") : t("events.newProject");
    const tool = (id: Panel, icon: LucideName, label: string, filled: boolean) =>
      <RoundButton key={id} icon={icon} label={label} aria-expanded={panel === id} data-filled={filled || undefined} onClick={() => {
        setPanel(panel === id ? null : id);
        if (id === "links" && !links.length) setLinks([{ url: "", label: "" }]);
        if (panel !== id) requestAnimationFrame(() => form.current?.querySelector<HTMLElement>(`[data-panel="${id}"] input`)?.focus());
      }} />;
    return <BottomSheet heading={heading} tint={tint} onClose={onClose} closeDisabled={saving} data-component="ProjectComposer"
      // A tap beside the form must not throw away changes to a project; Escape and × close it.
      onClick={editing ? (event) => { if (event.target === event.currentTarget) event.preventDefault(); } : undefined}
      picture={<div className="project-form-picture">
        {cover ? <img src={cover} alt="" /> : <TypePicture type={pictureType({ interests: tags.tags })} />}
      </div>}
      footer={<div className="project-form-end">
        {onDelete ? <RoundButton icon="trash-2" label={t("events.deleteProject")} tone="soft" size={56} iconSize={26} disabled={saving} onClick={onDelete} /> : null}
        <MainButton icon="check" type="submit" form={id} label={saving ? t("events.saving") : editing ? t("common.save") : t("events.createShort")} disabled={saving || busy || !title.trim()} />
        {onDelete ? <span /> : null}
      </div>}>
      {/* Only the button sends it: Enter in a link, place or tag must not publish the project. */}
      <form ref={form} id={id} className="project-form" onSubmit={submit} aria-label={heading} noValidate
        onKeyDown={(event) => { if (event.key === "Enter" && event.target instanceof HTMLInputElement) event.preventDefault(); }}>
        <button type="button" className="project-form-camera" aria-label={t("events.addPhotosVideos")} aria-expanded={panel === "media"} disabled={saving} onClick={() => {
          if (media.length) return setPanel(panel === "media" ? null : "media");
          setPanel("media");
          form.current?.querySelector<HTMLButtonElement>(".item-media-add")?.click();
        }}><Lucide name="camera" size={20} />{media.length || null}</button>
        <div className="project-form-panel" data-panel="media" hidden={panel !== "media"}>
          <ItemMediaField max={Math.min(10, MAX_POST_IMAGES)} value={media} onChange={setMedia} itemId={project?.id} label={t("events.addPhotosVideos")} disabled={saving} preview={!!preview} onBusy={setBusy} />
        </div>
        <input className="project-form-title" required maxLength={200} aria-label={t("events.projectName")} placeholder={t("events.projectName")} value={title} onChange={(e) => setTitle(e.currentTarget.value)} />
        <textarea maxLength={4000} rows={3} aria-label={t("events.fieldDescription")} placeholder={t("events.fieldDescription")} value={text} onChange={(e) => setText(e.currentTarget.value)} />
        <div className="project-form-bar">
          <div className="project-form-tools">
            {tool("links", "link", t("events.linksOptional"), links.some((link) => !!link.url.trim()))}
            {tool("tags", "tag", t("interests.tags"), tags.tags.length > 0)}
            {tool("date", "calendar", t("events.projectDateOptional"), !!start)}
            {tool("place", "map-pin", t("events.projectPlaceOptional"), !!place.trim())}
          </div>
          <div className="project-form-audience" role="radiogroup" aria-label={t("events.whoCanSee")}>
            {[...PROJECT_AUDIENCES].reverse().map(([value, label]) => <label key={value} title={t(label)}>
              <input type="radio" name={`${id}-audience`} value={value} aria-label={t(label)} checked={audience === value} disabled={editing && audience !== value} onChange={() => setAudience(value)} />
              {isAudienceKind(value) ? <ReachIcon value={value} size={value === "met" ? 20 : 18} /> : null}
            </label>)}
          </div>
        </div>
        <div className="project-form-panel" data-panel="links" hidden={panel !== "links"} role="group" aria-label={t("events.linksOptional")}>
          {links.map((link, index) => <div key={index} className="project-form-link">
            <input type="url" inputMode="url" placeholder={URL_PLACEHOLDER} aria-label={t("events.linkNumber", { number: index + 1 })} value={link.url}
              onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, url: e.currentTarget.value } : l)))} />
            <RoundButton icon="x" label={t("events.removeLink", { number: index + 1 })} onClick={() => setLinks(links.filter((_, i) => i !== index))} />
            <input maxLength={80} placeholder={t("events.linkLabel")} aria-label={t("events.linkLabel")} value={link.label}
              onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, label: e.currentTarget.value } : l)))} />
          </div>)}
          {links.length < 5 ? <button type="button" className="button" onClick={() => setLinks([...links, { url: "", label: "" }])}>{t("events.addLink")}</button> : null}
        </div>
        <div className="project-form-panel" data-panel="tags" hidden={panel !== "tags"}><TagEditor {...tags} /></div>
        <div className="project-form-panel" data-panel="date" hidden={panel !== "date"}><input type="datetime-local" aria-label={t("events.projectDateOptional")} value={start} onChange={(e) => setStart(e.currentTarget.value)} /></div>
        <div className="project-form-panel" data-panel="place" hidden={panel !== "place"}><input maxLength={300} aria-label={t("events.projectPlaceOptional")} placeholder={t("events.projectPlaceOptional")} value={place} onChange={(e) => setPlace(e.currentTarget.value)} /></div>
        {status ? <p className="project-form-message" role="status">{status}</p> : null}
        {error ? <p className="item-field-error project-form-message" role="alert">{error}</p> : null}
      </form>
    </BottomSheet>;
  }

  const Presentation = editing ? Modal : BottomSheet;
  return (
    <Presentation className={editing ? "item-composer" : "item-composer item-compose-sheet"} aria-label={editing ? t("events.editProject") : t("events.createProject")} onClose={onClose} data-component="ProjectComposer">
      <form onSubmit={submit} aria-label={editing ? t("events.editProject") : t("events.createProject")} noValidate>
        <header className="item-composer-header">
          <h2>{editing ? t("events.editProject") : t("events.projectComposerHeading")}</h2>
          <button type="button" className="item-composer-close" aria-label={t("common.close")} onClick={onClose}>×</button>
        </header>
        {!editing && <progress className="item-compose-progress" aria-label={t("events.creationProgress")} max={3} value={step + 1} />}
        <div className="item-compose-step" hidden={!editing && step !== 0}>
          <label>{t("events.projectName")}
            <input required maxLength={200} value={title} onChange={(e) => setTitle(e.currentTarget.value)} />
          </label>
          <label>{t("events.fieldDescription")}
            <textarea maxLength={4000} rows={4} value={text} onChange={(e) => setText(e.currentTarget.value)} />
          </label>
          <label>{t("events.projectDateOptional")}<input type="datetime-local" value={start} onChange={(event) => setStart(event.currentTarget.value)} /></label>
          <label>{t("events.projectPlaceOptional")}<input maxLength={300} value={place} onChange={(event) => setPlace(event.currentTarget.value)} /></label>
        </div>
        <div className="item-compose-step" hidden={!editing && step !== 1}>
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
          <TagEditor {...tags} />
        </div>
        <div className="item-compose-step" hidden={!editing && step !== 2}>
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
        </div>
        {progress ? <p className="item-status" role="status">{progress.stage === "checking" ? t("events.progressChecking") : progress.stage === "uploading" ? t("events.progressUploading") : t("events.progressSavingProject")}</p> : null}
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="item-composer-actions">
          <button type="button" className="button" onClick={!editing && step > 0 ? () => { setError(""); setStep(step - 1); } : onClose} disabled={saving}>
            {!editing && step > 0 ? t("common.back") : t("common.cancel")}
          </button>
          <button type="submit" className="button primary" disabled={saving || busy || !title.trim()}>
            {!editing && step < 2 ? t("common.continue") : saving ? t("events.saving") : editing ? t("events.saveChanges") : t("events.createProject")}
          </button>
        </footer>
      </form>
    </Presentation>
  );
}
