import { publishes, upgradeFromError } from "#lib/upgrade";
import { LiveUpgradeSheet } from "./UpgradeSheet";
import BottomSheet from "./BottomSheet";
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import AudienceIcon from "./AudienceIcon";
import { backend } from "#lib/backend";
import type { ItemMedia, PublishProgress } from "#lib/backend/types";
import { demo, notify } from "#lib/demo";
import type { ItemAudience, MessageMention, Project, ProjectBody } from "#lib/types";
import { fromRfc3339, itemError, toRfc3339, validHttps } from "#lib/gatherings";
import { mentionCandidates } from "#lib/chat-mentions";
import { followMentions, fromMention, pickPlace, pickText, placeBody, placeFromBody, removePlace, toMention } from "#lib/project-place";
import { ComposerActionIcon } from "./ComposerActionRow";
import MentionCard from "./MentionCard";
import MentionPicker from "./MentionPicker";
import { useMentions } from "./MentionSuggestions";
import { MAX_POST_IMAGES } from "#lib/demo-post-media";
import TagEditor, { useTags } from "./TagEditor";
import ItemMediaField from "./ItemMediaField";
import "./ItemComposer.css";
import "./ComposerActionRow.css";
import "./ProjectComposer.css";
import { t, useLanguage } from "#lib/i18n";

const URL_PLACEHOLDER = "https://"; // i18n-ignore: URL scheme

interface Props {
  project?: Project;
  /** A name to start with (a project created from the post composer's "@"). */
  initialTitle?: string;
  onClose: () => void;
  onSaved?: (id: string, title: string) => void;
  preview?: { audience?: ItemAudience; error?: string };
}

/**
 * Create or edit a project on one screen (owner-approved design, 23 Dec 2026): the name and
 * description first, large, with "@" mentions; everything else is an icon in the row below
 * (photos and videos, date, place, link, interests, who sees it) that adds a card with an X.
 * The same form creates and edits. Apple counterpart: ProjectComposer.swift.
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

type Sheet = "place" | "audience" | null;
const AUDIENCE_LABEL: Record<"public" | "met" | "close", "composer.audienceEveryone" | "composer.audiencePeopleMet" | "composer.audienceCloseFriends"> = {
  met: "composer.audiencePeopleMet", close: "composer.audienceCloseFriends", public: "composer.audienceEveryone",
};

function Glyph({ name }: { name: "calendar" | "link" | "tag" | "clock" }) {
  return <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    {name === "calendar" ? <><rect x="3" y="5" width="18" height="16" rx="3" /><path d="M8 3v4m8-4v4M3 10h18" /></>
      : name === "link" ? <><path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1" /><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1" /></>
      : name === "clock" ? <><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></>
      : <path d="M5 9h14M5 15h14M10 3 8 21m8-18-2 18" />}
  </svg>;
}

function ProjectComposerForm({ project, initialTitle, onClose, onSaved, preview }: Props) {
  useLanguage();
  const body = project?.body;
  const editing = !!project;
  const [title, setTitle] = useState(body?.title ?? project?.title ?? initialTitle ?? "");
  const [text, setText] = useState(body?.text ?? project?.description ?? "");
  const textField = useRef<HTMLTextAreaElement>(null);
  const mentions = useMentions(text, setText, textField, (body?.mentions ?? []).map(toMention));
  const saved = body?.starts_at ?? "";
  const savedLocal = saved.length > 10 ? fromRfc3339(saved) : { date: saved, time: "" };
  const [day, setDay] = useState(savedLocal.date);
  const [time, setTime] = useState(savedLocal.time);
  const [dated, setDated] = useState(!!savedLocal.date);
  const [timed, setTimed] = useState(!!savedLocal.time);
  const [place, setPlace] = useState(() => placeFromBody(body));
  const [links, setLinks] = useState<{ url: string; label: string }[]>((body?.links ?? []).map((l) => ({ url: l.url, label: l.label ?? "" })));
  const [audience, setAudience] = useState<ItemAudience>(preview?.audience ?? project?.audience ?? "met");
  const [media, setMedia] = useState<ItemMedia[]>(Array.from({ length: project?.mediaCount ?? 0 }, (_, keep) => ({ keep })));
  const openMedia = useRef<(() => void) | null>(null);
  const tags = useTags(body?.interests ?? project?.interests ?? [], title, text);
  const [showTags, setShowTags] = useState(false);
  const [sheet, setSheet] = useState<Sheet>(null);
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(false);
  const [progress, setProgress] = useState<PublishProgress | null>(null);
  const [error, setError] = useState(preview?.error ?? "");
  const named = mentions.named;
  const namedKey = named.map((m) => `${m.kind}:${m.id}`).join(",");
  // A space or event named in the description becomes the place unless one was chosen by hand.
  useEffect(() => setPlace((current) => followMentions(current, named)), [namedKey]);

  function today() {
    const d = new Date();
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    e.stopPropagation();
    if (!title.trim() || saving || busy) return;
    setError("");
    const startsAt = dated && day ? (timed && time ? toRfc3339(day, time) : day) : "";
    if (dated && day && timed && time && !startsAt) return setError(t("events.projectDateInvalid"));
    const kept = links.filter((l) => l.url.trim());
    if (kept.some((l) => !validHttps(l.url))) return setError(itemError("invalid_link"));
    if (preview) return;
    // A private event's name stays out of the body: people who can't open it learn nothing (PA-34).
    const linkedEvent = place.linked?.kind === "event" ? demo.events.find((e) => e.id === place.linked?.id) : undefined;
    const privateEvent = place.linked?.kind === "event" && (!linkedEvent || (linkedEvent.audience ?? "public") !== "public");
    const description = text.trim();
    const draft: ProjectBody = {
      ...(startsAt ? { starts_at: startsAt } : {}),
      ...placeBody(place, privateEvent),
      title: title.trim(), text: description,
      ...(kept.length ? { links: kept.map((l) => ({ url: l.url.trim(), ...(l.label.trim() ? { label: l.label.trim() } : {}) })) } : {}),
      ...(tags.tags.length ? { interests: tags.tags } : {}),
      ...(named.length ? { mentions: named.map(fromMention) } : {}),
    };
    setSaving(true);
    try {
      const result = await backend().projects!.save({ body: draft, audience, media, id: project?.id }, setProgress);
      if (result.status === "blocked") {
        setError(result.reason ? t("events.projectBlockedReason", { reason: result.reason }) : t("events.projectBlocked"));
        return;
      }
      notify(result.status === "held" ? t("events.projectHeld") : editing ? t("events.projectUpdated") : t("events.projectCreated"));
      onSaved?.(result.id, draft.title);
      onClose();
    } catch (failure) {
      if (upgradeFromError(failure, "project")) return;
      setError(itemError(failure));
    } finally {
      setSaving(false);
      setProgress(null);
    }
  }

  const label = editing ? t("events.editProject") : t("events.createProject");
  const shown = audience === "invited" ? "met" : audience;
  return (
    <BottomSheet className="item-composer item-compose-sheet project-form" aria-label={label} onClose={onClose} data-component="ProjectComposer">
      <form onSubmit={submit} aria-label={label} noValidate>
        <header className="item-composer-header">
          <h2>{label}</h2>
          <button type="button" className="item-composer-close" aria-label={t("common.close")} onClick={onClose}>×</button>
        </header>
        <input className="project-form-title" required maxLength={120} value={title} aria-label={t("events.projectName")}
          placeholder={t("events.projectNamePlaceholder")} onChange={(e) => setTitle(e.currentTarget.value)} />
        <textarea ref={textField} className="project-form-text" maxLength={4000} rows={3} value={text} aria-label={t("events.fieldDescription")}
          placeholder={t("events.projectDescriptionPlaceholder")} {...mentions.fieldProps}
          onChange={(e) => { setText(e.currentTarget.value); mentions.track(e.currentTarget); }} />
        {mentions.picker}
        <div className="project-form-cards">
          {place.linked ? <div className="project-form-card" data-testid="project-place">
            <MentionCard mention={place.linked} />
            <button type="button" className="project-form-x" aria-label={t("events.projectRemovePlace")} onClick={() => setPlace(removePlace(place))}>×</button>
          </div> : place.text ? <div className="project-form-card" data-testid="project-place">
            <span className="project-form-card-text"><ComposerActionIcon icon="location" /> {place.text}</span>
            <button type="button" className="project-form-x" aria-label={t("events.projectRemovePlace")} onClick={() => setPlace(removePlace(place))}>×</button>
          </div> : null}
          {dated ? <div className="project-form-card project-form-date">
            <Glyph name="calendar" />
            <strong>{t("events.projectStarts")}</strong>
            <input type="date" aria-label={t("events.projectStarts")} value={day} onChange={(e) => setDay(e.currentTarget.value)} />
            {timed ? <input type="time" aria-label={t("events.fieldTime")} value={time} onChange={(e) => setTime(e.currentTarget.value)} /> : null}
            <button type="button" className="project-form-time" aria-label={timed ? t("events.projectRemoveTime") : t("events.projectAddTime")}
              onClick={() => { setTimed(!timed); if (!timed && !time) setTime("18:00"); }}><Glyph name="clock" /></button>
            <button type="button" className="project-form-x" aria-label={t("events.projectRemoveDate")} onClick={() => { setDated(false); setTimed(false); setTime(""); }}>×</button>
          </div> : null}
          <ItemMediaField max={Math.min(10, MAX_POST_IMAGES)} value={media} onChange={setMedia} itemId={project?.id} label={t("events.addPhotosVideos")}
            disabled={saving} preview={!!preview} onBusy={setBusy} openRef={openMedia} />
          {links.map((link, index) => (
            <div key={index} className="project-form-card project-form-link">
              <span>
                <input type="url" inputMode="url" placeholder={URL_PLACEHOLDER} value={link.url} aria-label={t("events.linkNumber", { number: index + 1 })}
                  onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, url: e.currentTarget.value } : l)))} />
                <input maxLength={80} value={link.label} placeholder={t("events.linkLabel")} aria-label={t("events.linkLabel")}
                  onChange={(e) => setLinks(links.map((l, i) => (i === index ? { ...l, label: e.currentTarget.value } : l)))} />
              </span>
              <button type="button" className="project-form-x" aria-label={t("events.removeLink", { number: index + 1 })} onClick={() => setLinks(links.filter((_, i) => i !== index))}>×</button>
            </div>
          ))}
          {showTags || tags.tags.length ? <TagEditor {...tags} /> : null}
        </div>
        {progress ? <p className="item-status" role="status">{progress.stage === "checking" ? t("events.progressChecking") : progress.stage === "uploading" ? t("events.progressUploading") : t("events.progressSavingProject")}</p> : null}
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="composer-action-row project-form-row">
          <button type="button" className="composer-circle" aria-label={t("events.photosAndVideos")} data-active={media.length ? "" : undefined} onClick={() => openMedia.current?.()}><ComposerActionIcon icon="photos" /></button>
          <button type="button" className="composer-circle" aria-label={t("events.fieldDate")} data-active={dated ? "" : undefined} onClick={() => { if (!dated) { setDated(true); if (!day) setDay(today()); } }}><Glyph name="calendar" /></button>
          <button type="button" className="composer-circle" aria-label={t("events.projectAddPlace")} data-active={place.linked || place.text ? "" : undefined} onClick={() => setSheet("place")}><ComposerActionIcon icon="location" /></button>
          <button type="button" className="composer-circle" aria-label={t("events.addLink")} data-active={links.length ? "" : undefined} disabled={links.length >= 5} onClick={() => setLinks([...links, { url: "", label: "" }])}><Glyph name="link" /></button>
          <button type="button" className="composer-circle" aria-label={t("events.projectInterests")} data-active={showTags || tags.tags.length ? "" : undefined} onClick={() => setShowTags(true)}><Glyph name="tag" /></button>
          <button type="button" className="composer-circle" aria-label={t("composer.a11yAudience", { audience: t(AUDIENCE_LABEL[shown]) })} data-active={shown === "close" ? "" : undefined}
            title={editing ? t("events.audienceFixed") : undefined} onClick={() => setSheet("audience")}><AudienceIcon kind={shown} /></button>
          <button type="submit" className="button primary project-form-save" disabled={saving || busy || !title.trim()}>
            {saving ? t("events.saving") : editing ? t("events.saveChanges") : t("common.create")}
          </button>
        </footer>
      </form>
      {sheet === "place" ? <ProjectPlaceSearch onClose={() => setSheet(null)} onPick={(choice) => {
        setSheet(null);
        setPlace(choice.kind === "text" ? pickText(place, choice.text) : pickPlace(place, choice.mention));
      }} /> : null}
      {sheet === "audience" ? <BottomSheet className="project-audience-sheet" heading={t("composer.chooseAudience")} onClose={() => setSheet(null)} data-component="ProjectComposer">
        <div className="project-audience-options">
          {(["met", "close", "public"] as const).map((value) => (
            <button key={value} type="button" className="project-audience-option" aria-pressed={shown === value}
              disabled={editing && shown !== value} onClick={() => { setAudience(value); setSheet(null); }}>
              <AudienceIcon kind={value} /> {t(AUDIENCE_LABEL[value])}
            </button>
          ))}
          {editing ? <p className="project-audience-fixed">{t("events.audienceFixed")}</p> : null}
        </div>
      </BottomSheet> : null}
    </BottomSheet>
  );
}

/**
 * Stand-in for the shared place picker (PlaceChooser, being built for posts, chats and
 * projects): events and spaces as in the "@" list, or another place as text. Nothing is
 * preselected; one tap chooses. Swapped for the shared sheet when it lands.
 */
function ProjectPlaceSearch({ onPick, onClose }: { onPick: (choice: { kind: "linked"; mention: MessageMention } | { kind: "text"; text: string }) => void; onClose: () => void }) {
  const id = useId();
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  const results = mentionCandidates(query, { spaces: demo.spaces, events: demo.events, meId: demo.me.id });
  const typed = query.trim();
  return <BottomSheet className="project-place-sheet" heading={t("events.placeTitle")} onClose={onClose} data-component="ProjectComposer">
    <input className="project-place-search" type="search" autoFocus value={query} placeholder={t("events.placeSearch")} aria-label={t("events.placeSearch")}
      onChange={(e) => setQuery(e.currentTarget.value)} />
    <MentionPicker id={id} query={query} spaces={results.spaces} events={results.events} active={active}
      onPick={(candidate) => onPick({ kind: "linked", mention: candidate.mention })} onHover={setActive} />
    {typed ? <button type="button" className="project-place-other" onClick={() => onPick({ kind: "text", text: typed })}>
      <ComposerActionIcon icon="location" /> {t("events.placeUse", { text: typed })}
    </button> : null}
  </BottomSheet>;
}
