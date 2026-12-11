/**
 * Your own About me story, edited in place (owner request, 5 Dec 2026; lib/about-story.ts): add
 * prompt cards (a starting phrase from the curated list plus your answer), a linked project or a
 * few of your photo posts; edit, delete and reorder them by dragging the handle or with Move up /
 * Move down (also ↑/↓ on the handle). Each item is for "People you've met" (end-to-end encrypted
 * private profile) or "Everyone" (public profile; answers checked against the community
 * guidelines, only public projects and posts). The About me audience switch picks the version
 * (owner correction, 5 Dec 2026): for people you've met the whole story (a globe marks public
 * cards), for everyone only the public cards; a new card gets the selected audience and moving a
 * public card keeps the private ones in place. Every change saves at once. Guests have only the
 * private variant. Native: StoryViews.swift (OwnStoryView).
 */
import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent as ReactPointerEvent } from "react";
import { friendlyError } from "#lib/backend/errors";
import { t, useLanguage } from "#lib/i18n";
import type { OwnProfileApi } from "#lib/own-profile";
import {
  mergeStory, moveStoryItem, newStoryId, promptText, sameStory, splitStory, STORY_ANSWER_MAX, STORY_MAX_ITEMS,
  STORY_PHOTOS_MAX, STORY_PROMPTS, type StoryContent, type StoryItem, type StoryVisibility,
} from "#lib/about-story";
import { GlobeIcon } from "./AboutField";
import { gridImageSrc } from "./PostGrid";
import { isPublicProject, StoryItemView, useStorySources, type StorySources } from "./StoryView";
import "./StoryView.css";

type Kind = StoryContent["kind"];

/** Save the new order: the public list and/or the private list, whichever changed (public first). */
export async function saveStory(api: OwnProfileApi, next: StoryItem[], before: StoryItem[]) {
  const a = splitStory(next);
  const b = splitStory(before);
  if (!sameStory(a.public, b.public)) {
    if (!api.updatePublic) throw new Error("Only accounts can show story items to everyone.");
    await api.updatePublic({ story: a.public });
  }
  if (!sameStory(a.private, b.private)) {
    await api.updateShared((shared) => ({ ...shared, story: a.private.length ? a.private : null }));
  }
}

function itemTitle(item: StoryItem, sources: StorySources): string {
  if (item.kind === "prompt") return promptText(item.prompt);
  if (item.kind === "project") {
    const title = sources.projects.find(({ id }) => id === item.project)?.title?.trim();
    return title ? t("story.itemProject", { title }) : t("story.itemProjectUntitled");
  }
  return t("story.itemPhotos", { count: item.posts.length });
}

/** Moves one of the shown items; the items not shown keep their places in the full order. */
export function moveShown(all: StoryItem[], shown: StoryItem[], from: number, to: number): StoryItem[] {
  const moved = moveStoryItem(shown, from, to);
  const ids = new Set(shown.map(({ id }) => id));
  let next = 0;
  return all.map((item) => (ids.has(item.id) ? moved[next++] : item));
}

export default function OwnStory({ api, everyone = false }: { api: OwnProfileApi; everyone?: boolean }) {
  useLanguage();
  const account = !!api.updatePublic;
  const audience: StoryVisibility = account && everyone ? "public" : "met";
  const [items, setItems] = useState<StoryItem[] | null>(null);
  const [form, setForm] = useState<{ kind: Kind; item?: StoryItem } | null>(null);
  const [status, setStatus] = useState<"" | "saving" | "saved">("");
  const [error, setError] = useState("");
  const [drag, setDrag] = useState<{ id: string; from: number; over: number; dy: number; height: number } | null>(null);
  const list = useRef<HTMLOListElement>(null);
  const dragStart = useRef<{ y: number; mids: number[] } | null>(null);
  const sources = useStorySources("me", true, true);

  useEffect(() => {
    let live = true;
    void Promise.all([api.shared(), api.publicFields?.() ?? Promise.resolve(null)]).then(([shared, pub]) => {
      if (live) setItems(mergeStory(pub?.story ?? [], shared.story ?? []));
    }, () => live && setItems([]));
    return () => { live = false; };
  }, [api]);
  useEffect(() => { setForm(null); }, [audience]);
  if (!items) return null;
  const current = items;
  const shown = audience === "public" ? current.filter((item) => item.visibility === "public") : current;

  async function commit(next: StoryItem[]) {
    setItems(next);
    setStatus("saving");
    setError("");
    try {
      await saveStory(api, next, current);
      setStatus("saved");
    } catch (failure) {
      setItems(current);
      setStatus("");
      throw failure;
    }
  }
  function commitQuietly(next: StoryItem[]) {
    commit(next).catch((failure) => setError(friendlyError(failure, t("story.saveFailed"))));
  }
  function move(from: number, to: number) {
    if (to < 0 || to >= shown.length) return;
    commitQuietly(moveShown(current, shown, from, to));
  }
  function remove(id: string) {
    if (form?.item?.id === id) setForm(null);
    commitQuietly(current.filter((item) => item.id !== id));
  }
  async function saveForm(item: StoryItem) {
    const index = current.findIndex(({ id }) => id === item.id);
    await commit(index < 0 ? [...current, item] : current.map((existing) => (existing.id === item.id ? item : existing)));
    setForm(null);
  }

  // Drag to reorder: the handle follows the pointer; the rows it passes make room.
  function onPointerDown(event: ReactPointerEvent<HTMLButtonElement>, index: number, id: string) {
    if (event.button !== 0) return;
    event.preventDefault();
    event.currentTarget.setPointerCapture(event.pointerId);
    const rows = Array.from(list.current?.children ?? []) as HTMLElement[];
    const rects = rows.map((row) => row.getBoundingClientRect());
    dragStart.current = { y: event.clientY, mids: rects.map((rect) => rect.top + rect.height / 2) };
    setDrag({ id, from: index, over: index, dy: 0, height: (rects[index]?.height ?? 0) + 12 });
  }
  function onPointerMove(event: ReactPointerEvent<HTMLButtonElement>) {
    const start = dragStart.current;
    if (!drag || !start) return;
    const dy = event.clientY - start.y;
    const centre = start.mids[drag.from] + dy;
    const over = start.mids.filter((mid, index) => index !== drag.from && mid < centre).length;
    setDrag({ ...drag, dy, over });
  }
  function onPointerUp() {
    if (!drag) return;
    const { from, over } = drag;
    dragStart.current = null;
    setDrag(null);
    if (from !== over) move(from, over);
  }
  function shiftOf(index: number): number {
    if (!drag || index === drag.from) return drag && index === drag.from ? drag.dy : 0;
    if (drag.from < drag.over && index > drag.from && index <= drag.over) return -drag.height;
    if (drag.from > drag.over && index >= drag.over && index < drag.from) return drag.height;
    return 0;
  }
  function onHandleKey(event: KeyboardEvent, index: number) {
    if (event.key === "ArrowUp" || event.key === "ArrowDown") {
      event.preventDefault();
      move(index, index + (event.key === "ArrowUp" ? -1 : 1));
    }
  }

  const full = current.length >= STORY_MAX_ITEMS;
  return (
    <section className="own-about-group sc-profilepage panel stack about-story-editor" aria-label={t("story.storyHeading")} data-component="OwnAbout">
      <h2>{t("story.storyHeading")}</h2>
      <p className="story-hint" data-component="OwnStory">
        {t("story.storyHint")}
      </p>
      {shown.length ? (
        <ol className="story-list" ref={list} data-component="OwnStory">
          {shown.map((item, index) => {
            const title = itemTitle(item, sources);
            const editing = form?.item?.id === item.id;
            return (
              <li key={item.id} className={`story-row${drag?.id === item.id ? " dragging" : ""}`} data-story-id={item.id} data-story-kind={item.kind}
                style={drag ? { transform: `translateY(${shiftOf(index)}px)` } : undefined} data-component="OwnStory">
                {editing ? (
                  <StoryForm kind={item.kind} item={item} audience={item.visibility} sources={sources} onCancel={() => setForm(null)} onSave={saveForm} />
                ) : (
                  <>
                    <StoryItemView item={item} sources={sources} />
                    {item.kind !== "prompt" && sources.loaded && !hasContent(item, sources) ? (
                      <p className="story-missing" data-component="OwnStory">
                        {item.kind === "project" ? t("story.projectGone") : t("story.photosGone")}
                      </p>
                    ) : null}
                    <div className="story-row-bar" data-component="OwnStory">
                      {audience === "met" && item.visibility === "public" ? (
                        <span className="story-visibility" title={t("story.everyoneCanSeeCard")} data-component="OwnStory"><GlobeIcon />{t("story.audienceEveryone")}</span>
                      ) : <span />}
                      <span className="story-tools" data-component="OwnStory">
                      <button type="button" className="story-tool handle" aria-label={t("story.a11yDrag", { title })}
                        aria-keyshortcuts="ArrowUp ArrowDown" title={t("story.dragTitle")}
                        onPointerDown={(event) => onPointerDown(event, index, item.id)} onPointerMove={onPointerMove}
                        onPointerUp={onPointerUp} onPointerCancel={onPointerUp} onKeyDown={(event) => onHandleKey(event, index)}
                        data-component="OwnStory">
                        <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="M5 3h1v1H5zm5 0h1v1h-1zM5 7.5h1v1H5zm5 0h1v1h-1zM5 12h1v1H5zm5 0h1v1h-1z" stroke="currentColor" strokeWidth="1.4" /></svg>
                      </button>
                      <button type="button" className="story-tool" aria-label={t("story.a11yMoveUp", { title })} disabled={index === 0} onClick={() => move(index, index - 1)} data-component="OwnStory">↑</button>
                      <button type="button" className="story-tool" aria-label={t("story.a11yMoveDown", { title })} disabled={index === shown.length - 1} onClick={() => move(index, index + 1)} data-component="OwnStory">↓</button>
                      <button type="button" className="story-tool" aria-label={t("story.a11yEdit", { title })} title={t("common.edit")} onClick={() => setForm({ kind: item.kind, item })} data-component="OwnStory">
                        <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="M10.5 2.5l3 3L6 13H3v-3z" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round" /></svg>
                      </button>
                      <button type="button" className="story-tool danger" aria-label={t("story.a11yDelete", { title })} title={t("common.delete")} onClick={() => remove(item.id)} data-component="OwnStory">
                        <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="M3 4.5h10M6.5 4.5V3h3v1.5M4.5 4.5l.7 9h5.6l.7-9" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round" /></svg>
                      </button>
                      </span>
                    </div>
                  </>
                )}
              </li>
            );
          })}
        </ol>
      ) : null}
      {form && !form.item ? (
        <StoryForm kind={form.kind} audience={audience} sources={sources} onCancel={() => setForm(null)} onSave={saveForm} />
      ) : (
        <div className="story-add" role="group" aria-label={t("story.a11yAddToStory")} data-component="OwnStory">
          <button type="button" className="button" disabled={full} onClick={() => setForm({ kind: "prompt" })}>{t("story.addPrompt")}</button>
          <button type="button" className="button" disabled={full} onClick={() => setForm({ kind: "project" })}>{t("story.addProject")}</button>
          <button type="button" className="button" disabled={full} onClick={() => setForm({ kind: "photos" })}>{t("story.addPhotos")}</button>
        </div>
      )}
      {full ? <p className="story-hint" data-component="OwnStory">{t("story.storyFull", { count: STORY_MAX_ITEMS })}</p> : null}
      <p className="story-status" role={error ? "alert" : "status"} data-component="OwnStory">
        {error || (status === "saved" ? t("story.savedCheck") : status === "saving" ? t("story.saving") : "")}
      </p>
    </section>
  );
}

function hasContent(item: StoryItem, sources: StorySources): boolean {
  if (item.kind === "project") return sources.projects.some(({ id }) => id === item.project);
  if (item.kind === "photos") return item.posts.some((id) => sources.posts.some((post) => post.id === id));
  return true;
}

interface FormProps {
  kind: Kind;
  item?: StoryItem;
  /** Who sees it: the selected About me version for a new item, else the item's own. */
  audience: StoryVisibility;
  sources: StorySources;
  onCancel: () => void;
  /** Throws (a server code or message) when it can't be saved. */
  onSave: (item: StoryItem) => Promise<void>;
}

/** Add or edit one item for the given audience. */
function StoryForm({ kind, item, audience, sources, onCancel, onSave }: FormProps) {
  const visibility = audience;
  const [prompt, setPrompt] = useState(item?.kind === "prompt" ? item.prompt : "");
  const [choosing, setChoosing] = useState(kind === "prompt" && !prompt);
  const [answer, setAnswer] = useState(item?.kind === "prompt" ? item.answer : "");
  const [project, setProject] = useState(item?.kind === "project" ? item.project : "");
  const [posts, setPosts] = useState<string[]>(item?.kind === "photos" ? item.posts : []);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const answerBox = useRef<HTMLTextAreaElement>(null);
  useEffect(() => { if (!choosing) answerBox.current?.focus(); }, [choosing]);
  const everyone = visibility === "public";
  const projects = sources.projects;
  const photos = sources.posts;
  const allowedProject = (id: string) => !everyone || projects.some((p) => p.id === id && isPublicProject(p));
  const allowedPost = (id: string) => !everyone || photos.some((p) => p.id === id && p.audience === "public");
  const content: StoryContent | null = kind === "prompt"
    ? (prompt && answer.trim() ? { kind, prompt, answer: answer.trim() } : null)
    : kind === "project" ? (project && allowedProject(project) ? { kind, project } : null)
    : (posts.length && posts.every(allowedPost) ? { kind, posts } : null);
  const heading = item ? t("common.edit") : kind === "prompt" ? t("story.formAddPrompt") : kind === "project" ? t("story.formLinkProject") : t("story.formAddPhotos");

  async function save() {
    if (!content || saving) return;
    setSaving(true);
    setError("");
    try {
      await onSave({ id: item?.id ?? newStoryId(), visibility, ...content });
    } catch (failure) {
      setError(friendlyError(failure, t("story.saveFailed")));
      setSaving(false);
    }
  }

  return (
    <div className="story-form" role="group" aria-label={heading} data-story-form={kind}
      onKeyDown={(event) => { if (event.key === "Escape") { event.stopPropagation(); onCancel(); } }} data-component="OwnStory">
      <h3>{heading}</h3>
      {kind === "prompt" ? (
        choosing ? (
          <>
            <span className="story-label" id="story-prompts-label" data-component="OwnStory">{t("story.pickPrompt")}</span>
            <div className="story-prompts" role="group" aria-labelledby="story-prompts-label" data-component="OwnStory">
              {STORY_PROMPTS.map((option) => (
                <button key={option.id} type="button" className="story-choice" aria-pressed={option.id === prompt}
                  onClick={() => { setPrompt(option.id); setChoosing(false); }} data-component="OwnStory">{promptText(option.id)}</button>
              ))}
            </div>
          </>
        ) : (
          <>
            <div className="story-picked" data-component="OwnStory">
              <span>{promptText(prompt)}</span>
              <button type="button" className="story-tool" onClick={() => setChoosing(true)} data-component="OwnStory">{t("story.change")}</button>
            </div>
            <textarea ref={answerBox} aria-label={t("story.a11yAnswerTo", { prompt: promptText(prompt) })} value={answer} maxLength={STORY_ANSWER_MAX} rows={3}
              placeholder={t("story.answerPlaceholder")} onChange={(event) => { setAnswer(event.currentTarget.value); setError(""); }}
              onKeyDown={(event) => { if (event.key === "Enter" && (event.metaKey || event.ctrlKey)) { event.preventDefault(); void save(); } }} />
          </>
        )
      ) : kind === "project" ? (
        projects.length ? (
          <div className="story-pick-projects" role="group" aria-label={t("story.a11yYourProjects")} data-component="OwnStory">
            {projects.map((option) => (
              <button key={option.id} type="button" className="story-choice" aria-pressed={option.id === project}
                disabled={everyone && !isPublicProject(option)} onClick={() => setProject(option.id)} data-component="OwnStory">{option.title}</button>
            ))}
          </div>
        ) : <p className="story-hint" data-component="OwnStory">{sources.loaded ? t("story.noProjects") : t("story.loadingProjects")}</p>
      ) : (
        photos.length ? (
          <>
            <span className="story-label" data-component="OwnStory">{t("story.photosPick", { max: STORY_PHOTOS_MAX, count: posts.length })}</span>
            <div className="story-pick-photos" role="group" aria-label={t("story.a11yYourPhotoPosts")} data-component="OwnStory">
              {photos.map((post) => {
                const picked = posts.includes(post.id);
                return (
                  <button key={post.id} type="button" className="story-pick-photo" aria-pressed={picked} data-post-id={post.id}
                    aria-label={post.text ? t("story.a11yPhotoPostText", { text: post.text }) : t("story.a11yPhotoPost")}
                    disabled={!picked && (posts.length >= STORY_PHOTOS_MAX || (everyone && post.audience !== "public"))}
                    onClick={() => setPosts(picked ? posts.filter((id) => id !== post.id) : [...posts, post.id])} data-component="OwnStory">
                    <img src={gridImageSrc(post)} alt="" width={120} height={120} />
                    {picked ? <span className="story-pick-mark" aria-hidden="true" data-component="OwnStory">{posts.indexOf(post.id) + 1}</span> : null}
                  </button>
                );
              })}
            </div>
          </>
        ) : <p className="story-hint" data-component="OwnStory">{sources.loaded ? t("story.noPhotos") : t("story.loadingPhotos")}</p>
      )}
      <div className="story-form-row" data-component="OwnStory">
        {kind === "prompt" && !choosing ? <span className="story-count" data-component="OwnStory">{answer.length}/{STORY_ANSWER_MAX}</span> : null}
        <button type="button" className="story-tool" onClick={onCancel} data-component="OwnStory">{t("common.cancel")}</button>
        <button type="button" className="button primary" disabled={!content || saving} onClick={() => void save()}>{saving ? t("story.saving") : t("common.save")}</button>
      </div>
      {error ? <p className="story-status" role="alert" data-component="OwnStory">{error}</p> : null}
    </div>
  );
}
