import { mentionDetail, projectMention } from "#lib/chat-mentions";
import { postGatherings, projectNamedInPost } from "#lib/post-gatherings";
import { ownMatchKeys } from "#lib/interests";
import InterestChips from "./InterestChips";
import PostMediaViewer from "./PostMediaViewer";
import { useEffect, useReducer, useState } from "react";
import { demo, notify, personById, saveDemo } from "#lib/demo";
import { backend } from "#lib/backend";
import { postMedia } from "#lib/demo-post-store";
import { itemError, itemProjects } from "#lib/gatherings";
import type { Post } from "#lib/types";
import MediaBadges from "./MediaBadges";
import ProjectComposer from "./ProjectComposer";
import ReportDialog from "./ReportDialog";
import { AudienceBadge } from "./EventDetailParts";
import { canViewPost } from "#lib/circles";
import { avatarSrc, pictureSrc } from "#lib/media";
import { useStore } from "#lib/store";
import { t, useLanguage } from "#lib/i18n";
import GatheringShare from "./GatheringShare";
import GatheringCard from "./GatheringCard";
import Icon from "./Icon";
import PaneClose from "./PaneClose";
import BottomSheet from "./BottomSheet";
import { MainButton } from "./ActionRow";
import ProjectOpen from "./ProjectOpen";
import { REFINED } from "#lib/refined";
import "./ProjectDetail.css";

interface Props {
  projectId: string;
  /** The refined design names the page it goes back to. */
  backLabel?: string;
  onBack: () => void;
  onOpen: (kind: "profile" | "post" | "event" | "space", id: string) => void;
}

export default function ProjectDetail({ projectId, backLabel, onBack, onOpen }: Props) {
  useStore();
  useLanguage();
  const [, refresh] = useReducer((n: number) => n + 1, 0);
  const [viewing, setViewing] = useState<{ post: Post; index: number } | null>(null);
  const [editing, setEditing] = useState(false);
  const [reporting, setReporting] = useState(false);
  const [loadingUpdates, setLoadingUpdates] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const project = demo.projects.find(({ id }) => id === projectId) ?? itemProjects.get(projectId);
  // Real build: a project page opened from a link or after a reload isn't in this session's
  // lists yet, so it is fetched by id (opened by the core when it is end-to-end encrypted).
  const [lookup, setLookup] = useState<"idle" | "loading" | "missing">("idle");
  const known = !!project;
  useEffect(() => {
    const get = backend().projects?.get;
    if (known || !get) return;
    let live = true;
    setLookup("loading");
    get(projectId).then((found) => {
      if (!live) return;
      setLookup(found ? "idle" : "missing");
      refresh();
    }).catch(() => { if (live) setLookup("missing"); });
    return () => { live = false; };
  }, [projectId, known]);
  const media = project?.mediaCount ? postMedia({ id: project.id } as Post) : [];
  const real = !!project?.body;
  const posts = project ? demo.posts.flatMap((post) => {
    const linked = project.postIds?.includes(post.id) || projectNamedInPost(post.text, project.title)
      || postGatherings(post.text).links.some((item) => item.kind === "project" && item.id === project.id);
    if (!linked || post.dummy || (post.status && post.status !== "published")) return [];
    const author = personById(post.authorId);
    return canViewPost(post, author, demo.me.id) ? [{ post, author }] : [];
  }).sort((a, b) => (b.post.createdAt ?? "").localeCompare(a.post.createdAt ?? "")) : [];
  const gallery = posts.flatMap(({ post }) => {
    const attachments = postMedia(post);
    return attachments.length
      ? attachments.flatMap((attachment, index) => attachment.document ? [] : [
        { post, index, image: attachment.feed || attachment.thumbnail, video: attachment.kind === "video" },
      ])
      : post.image ? [{ post, index: 0, image: pictureSrc(`post/${post.id}`, post.image), video: !!post.video }] : [];
  });
  const events = (project?.eventIds ?? []).flatMap((id) => {
    const event = demo.events.find((item) => item.id === id);
    return event ? [event] : [];
  });
  const space = demo.spaces.find(({ id }) => id === project?.spaceId);

  const galleryGrid = gallery.length ? <ul className="project-updates-grid" aria-label={t("events.updatePhotosVideos")}>
              {gallery.map(({ post, index, image, video }) => (
                <li key={`${post.id}:${index}`}>
                  <button type="button" className="project-update-media" aria-label={video ? t("events.openUpdateVideo") : t("events.openUpdatePhoto")}
                    onClick={() => setViewing({ post, index })}>
                    <img src={image} alt="" loading="lazy" decoding="async" />
                    {video && <span aria-hidden="true">▶</span>}
                  </button>
                </li>
              ))}
            </ul> : null;
  const viewer = viewing && <PostMediaViewer post={viewing.post} initialAttachment={viewing.index}
            onAuthor={(id) => { setViewing(null); onOpen("profile", id); }} onClose={() => setViewing(null)} />;
  const older = backend().posts.hasOlder?.() && <button className="button outline" type="button" disabled={loadingUpdates}
            onClick={async () => {
              setLoadingUpdates(true);
              try { await backend().posts.loadOlder?.(); }
              catch { notify(t("events.olderUnavailable")); }
              finally { setLoadingUpdates(false); }
            }}>{loadingUpdates ? t("events.loadingOlder") : t("events.olderUpdates")}</button>;
  const remove = () => {
    if (project) void backend().projects!.remove(project.id).then(() => { notify(t("events.projectDeleted")); onBack(); }).catch((error) => notify(itemError(error)));
  };
  const dialogs = project ? <>
          {editing ? <ProjectComposer project={project} onClose={() => setEditing(false)} onDelete={REFINED ? () => { setEditing(false); setConfirming(true); } : undefined} onSaved={() => {
            void backend().projects!.of(project.ownerId === "me" || project.own ? "me" : project.ownerId ?? "").then(refresh).catch(() => {});
          }} /> : null}
          {reporting ? (
            <ReportDialog kind="post" noun="project" encrypted={project.audience !== "public"} onClose={() => setReporting(false)}
              onSend={async (reason, note) => {
                await backend().projects!.report?.(project.id, reason, note);
                notify(t("events.reportProjectThanks"));
                onBack();
              }} />
          ) : null}
  </> : null;

  return (
    <article className="project-detail" data-component="ProjectDetail">
      <button className="back project-breadcrumb" aria-label={REFINED && backLabel ? t("events.backTo", { label: backLabel }) : t("events.backToProjects")} onClick={onBack}>
        <PaneClose />
        <Icon name="memberBack" width={REFINED ? 14 : 11} height={REFINED ? 24 : 20} />
        <span>{REFINED && backLabel || t("events.projects")}</span>
      </button>
      {project && REFINED ? <>
        <ProjectOpen project={project} media={media} posts={posts.map(({ post }) => post)} events={events} space={real ? undefined : space} older={older} gallery={galleryGrid}
          onOpen={onOpen} onEdit={() => setEditing(true)} onReport={() => setReporting(true)} />
        {viewer}
        {dialogs}
        {confirming ? <BottomSheet role="alertdialog" heading={t("events.deleteProjectTitle")} onClose={() => setConfirming(false)}
          footer={<MainButton icon="trash-2" label={t("common.delete")} onClick={() => { setConfirming(false); remove(); }} />}>
          <p className="project-form-message">{t("events.deleteProjectBody")}</p>
        </BottomSheet> : null}
      </> : project ? (
        <div className="project-detail-content">
          <header className="project-header">
            {media.length ? (
              <span className="event-cover">
                {media[0].kind === "video"
                  ? <video className="project-hero" src={media[0].source || undefined} poster={media[0].feed} controls playsInline aria-label={t("events.projectVideo")} />
                  : <img className="project-hero" src={media[0].feed} alt="" />}
                <MediaBadges ai={project.ai} />
              </span>
            ) : project.image ? <img className="project-hero" src={pictureSrc(`project/${project.id}`, project.image)} alt="" /> : null}
            <h1>{project.title}</h1>
            {real ? <AudienceBadge event={{ audience: project.audience, status: project.status }} /> : (
            <button className="project-follow" aria-pressed={!!project.following} onClick={() => {
              project.following = !project.following;
              saveDemo();
            }}>
              {project.following ? t("events.followingProject") : t("events.followProject")}
            </button>)}
          </header>
          <GatheringShare kind="project" id={project.id} audience={project.audience} authorId={project.ownerId} own={project.own || project.ownerId === demo.me.id} />
          {(project.body?.starts_at || project.body?.location) && <p>{mentionDetail(projectMention(project))}</p>}
          <p className="project-description">{project.description}</p>
          <InterestChips items={(project.interests ?? []).map((key) => ({ key, private: false }))} mine={ownMatchKeys(demo.me)} />
          {!!gallery.length && <section className="project-related" aria-label={t("events.projectUpdates")}>
            <h2>{t("events.projectUpdates")}</h2>
            {galleryGrid}
          </section>}
          {older}
          {viewer}
          {media.length > 1 ? (
            <ul className="project-media" aria-label={t("events.photosAndVideos")}>
              {media.slice(1).map((view, index) => <li key={index}><img src={view.thumbnail} alt={view.kind === "video" ? t("events.video") : t("events.photo")} /></li>)}
            </ul>
          ) : null}
          {project.links?.length ? (
            <ul className="project-links" aria-label={t("events.links")}>
              {project.links.map((link) => (
                <li key={link.url}><a href={link.url} target="_blank" rel="noopener noreferrer nofollow" referrerPolicy="no-referrer">{link.label || new URL(link.url).hostname.replace(/^www\./, "")} ↗</a></li>
              ))}
            </ul>
          ) : null}
          {real ? (
            <div className="event-action-row">
              {project.own ? (
                <>
                  <button className="button outline" onClick={() => setEditing(true)}>{t("events.editProject")}</button>
                  <button className="button outline danger" onClick={() => setConfirming(true)}>{t("events.deleteProject")}</button>
                </>
              ) : <button className="button outline" onClick={() => setReporting(true)}>{t("events.reportProject")}</button>}
            </div>
          ) : null}
          {confirming ? (
            <div className="event-confirm" role="alertdialog" aria-label={t("events.deleteProjectTitle")}>
              <p>{t("events.deleteProjectBody")}</p>
              <button className="button" onClick={() => setConfirming(false)}>{t("events.keepIt")}</button>
              <button className="button primary danger" onClick={() => {
                setConfirming(false);
                remove();
              }}>{t("common.delete")}</button>
            </div>
          ) : null}
          {dialogs}
          {!real && space && (
            <button className="project-space" onClick={() => onOpen("space", space.id)}>
              {t("events.exploreSpace")}
            </button>
          )}
          {!real ? <><section>
            <h2>{t("events.peopleMaking")}</h2>
            <div className="project-members">
              {project.memberIds.map((id) => {
                const member = personById(id);
                return (
                  <button key={id} onClick={() => onOpen("profile", id)}>
                    <img src={avatarSrc(member)} alt="" />
                    {member.name}
                  </button>
                );
              })}
            </div>
          </section>
          <section className="project-related">
            <h2>{t("events.relatedPosts")}</h2>
            {posts.map(({ post, author }) => (
              <button key={post.id} className="project-post" onClick={() => onOpen("post", post.id)}>
                <strong>{author.name}</strong>
                <span>{postGatherings(post.text).text}</span>
              </button>
            ))}
            {!posts.length && <p>{t("events.noRelatedPosts")}</p>}
          </section>
          <section className="project-related">
            <h2>{t("events.relatedEvents")}</h2>
            {events.map((event) => (
              <GatheringCard key={event.id} kind="event" item={event} onOpen={() => onOpen("event", event.id)} />
            ))}
            {!events.length && <p>{t("events.noRelatedEvents")}</p>}
          </section></> : null}
        </div>
      ) : lookup === "loading" ? <p className="project-detail-content" role="status">{t("events.projectLoading")}</p>
        : <p className="project-detail-content">{t("events.projectUnavailable")}</p>}
    </article>
  );
}
