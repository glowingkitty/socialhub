/**
 * The About me story as others see it, and the item views the own editor reuses (owner request,
 * 5 Dec 2026; lib/about-story.ts): prompt cards, a small linked project card that opens the
 * project, and square highlighted photos that open their post. Projects and photos are resolved
 * through the viewer's normal access path (their projects tab and the author's posts as this
 * viewer may see them), so anything this viewer can't see is skipped silently. An empty story
 * shows nothing. Native: StoryViews.swift.
 */
import { useEffect, useState } from "react";
import { backend, REAL_BACKEND } from "#lib/backend";
import { canViewPost } from "#lib/circles";
import { demo, personById } from "#lib/demo";
import { postMedia } from "#lib/demo-post-store";
import { pictureSrc } from "#lib/media";
import { openPanel } from "#lib/panels";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import { promptText, type StoryItem } from "#lib/about-story";
import type { Post, Project } from "#lib/types";
import PostCard from "./PostCard";
import PostSheet from "./PostSheet";
import { gridImageSrc, hasPostMedia } from "./PostGrid";
import "./StoryView.css";

/** A photo post: has media and its first attachment is not a video. */
export function isImagePost(post: Post): boolean {
  const first = postMedia(post)[0];
  return hasPostMedia(post) && !post.video && first?.kind !== "video" && !!(first || post.image);
}

export interface StorySources {
  /** Projects of this person the viewer may see. */
  projects: Project[];
  /** Image posts of this person the viewer may see. */
  posts: Post[];
  loaded: boolean;
}

/**
 * The person's projects and image posts as this viewer may see them. `personId` is "me" for your
 * own. Only loaded when the story links any.
 */
export function useStorySources(personId: string, wantProjects: boolean, wantPosts: boolean): StorySources {
  useStore();
  const [remoteProjects, setRemoteProjects] = useState<Project[] | null>(null);
  const [remotePosts, setRemotePosts] = useState<Post[] | null>(null);
  useEffect(() => {
    if (!REAL_BACKEND || !wantProjects) return;
    let live = true;
    void backend().projects?.of(personId).then((list) => live && setRemoteProjects(list), () => live && setRemoteProjects([]));
    return () => { live = false; };
  }, [personId, wantProjects]);
  useEffect(() => {
    const load = backend().posts.authorPosts;
    if (!REAL_BACKEND || !wantPosts || !load) return;
    let live = true;
    void load(personId).then((list) => live && setRemotePosts(list), () => live && setRemotePosts([]));
    return () => { live = false; };
  }, [personId, wantPosts, demo.posts.length]);
  const person = personById(personId);
  const projects = REAL_BACKEND ? remoteProjects ?? [] : demo.projects.filter((project) => project.memberIds.includes(personId));
  const known = new Set(demo.posts.map(({ id }) => id));
  const posts = [...demo.posts, ...(remotePosts ?? []).filter(({ id }) => !known.has(id))]
    .filter((post) => post.authorId === person.id && canViewPost(post, person, demo.me.id) && isImagePost(post));
  return { projects, posts, loaded: !REAL_BACKEND || ((!wantProjects || remoteProjects !== null) && (!wantPosts || remotePosts !== null)) };
}

/** Your own projects that may be shown to everyone (public; demo projects have no audience). */
export const isPublicProject = (project: Project) => !project.audience || project.audience === "public";

export function StoryPrompt({ prompt, answer }: { prompt: string; answer: string }) {
  return (
    <article className="story-card story-prompt" data-component="StoryView">
      <p className="story-prompt-text" data-component="StoryView">{promptText(prompt)}</p>
      <p className="story-answer" data-component="StoryView">{answer}</p>
    </article>
  );
}

export function projectCover(project: Project): string | undefined {
  return project.mediaCount ? postMedia({ id: project.id } as Post)[0]?.thumbnail : project.image ? pictureSrc(`project/${project.id}`, project.image, "square") : undefined;
}

/** The small linked project card: opens the project. */
export function StoryProject({ project }: { project: Project }) {
  const cover = projectCover(project);
  return (
    <button type="button" className="story-card story-project" aria-label={t("story.a11yOpenProject", { title: project.title })}
      onClick={() => void openPanel({ kind: "project", id: project.id }, { preserveParent: true })} data-component="StoryView">
      {cover ? <img src={cover} alt="" width={64} height={64} data-component="StoryView" /> : <span className="story-project-blank" aria-hidden="true" data-component="StoryView" />}
      <span className="story-project-text" data-component="StoryView">
        <small data-component="StoryView">{t("story.projectLabel")}</small>
        <strong data-component="StoryView">{project.title}</strong>
        {project.description ? <span className="story-project-description" data-component="StoryView">{project.description}</span> : null}
      </span>
    </button>
  );
}

/** Highlighted photos: square images; a tap opens the post. */
export function StoryPhotos({ posts }: { posts: Post[] }) {
  const [open, setOpen] = useState<Post | null>(null);
  return (
    <div className={`story-photos count-${Math.min(posts.length, 3)}`} data-component="StoryView">
      {posts.map((post) => (
        <button key={post.id} type="button" className="story-photo" data-post-id={post.id}
          aria-label={post.text ? t("story.a11yOpenPhotoPostText", { text: post.text }) : t("story.a11yOpenPhotoPost")} onClick={() => setOpen(post)} data-component="StoryView">
          <img src={gridImageSrc(post)} alt={post.imageAlt || ""} loading="lazy" decoding="async" width={300} height={300} data-component="StoryView" />
        </button>
      ))}
      {open ? (
        <PostSheet label={t("story.postSheetLabel")} onClose={() => setOpen(null)}>
          <PostCard post={open} onAuthor={(id) => { setOpen(null); void openPanel({ kind: "profile", id }); }} />
        </PostSheet>
      ) : null}
    </div>
  );
}

/** One item as this viewer sees it; null when its project or photos aren't available. */
export function StoryItemView({ item, sources }: { item: StoryItem; sources: StorySources }) {
  if (item.kind === "prompt") return <StoryPrompt prompt={item.prompt} answer={item.answer} />;
  if (item.kind === "project") {
    const project = sources.projects.find(({ id }) => id === item.project);
    return project ? <StoryProject project={project} /> : null;
  }
  const posts = item.posts.map((id) => sources.posts.find((post) => post.id === id)).filter((post): post is Post => !!post);
  return posts.length ? <StoryPhotos posts={posts} /> : null;
}

/** Someone's story (or your own public view). Nothing when there is nothing to show. */
export default function StoryView({ personId, items, label }: { personId: string; items: StoryItem[]; label: string }) {
  const sources = useStorySources(personId, items.some((item) => item.kind === "project"), items.some((item) => item.kind === "photos"));
  const shown = items.filter((item) => item.kind === "prompt"
    || (item.kind === "project" ? sources.projects.some(({ id }) => id === item.project) : item.posts.some((id) => sources.posts.some((post) => post.id === id))));
  if (!shown.length) return null;
  return (
    <section className="about-story sc-profilepage" aria-label={label} data-component="StoryView">
      <ol className="story-list" data-component="StoryView">
        {shown.map((item) => (
          <li key={item.id} className="story-entry" data-story-kind={item.kind} data-component="StoryView">
            <StoryItemView item={item} sources={sources} />
          </li>
        ))}
      </ol>
    </section>
  );
}
