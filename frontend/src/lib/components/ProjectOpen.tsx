import { useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { demo } from "#lib/demo";
import type { PostMediaView } from "#lib/demo-post-store";
import { AUDIENCE_BADGE } from "#lib/gatherings";
import { t } from "#lib/i18n";
import { mentionDetail, projectMention } from "#lib/chat-mentions";
import { ownMatchKeys } from "#lib/interests";
import { avatarSrc } from "#lib/media";
import { gatheringLink } from "#lib/post-gatherings";
import { peopleLine, projectCover, projectPeople, useCoverTint } from "#lib/project-look";
import { pictureType } from "#lib/type-pictures";
import type { EventItem, Post, Project, SpaceItem } from "#lib/types";
import ActionRow from "./ActionRow";
import { isAudienceKind } from "./AudienceIcon";
import { AudienceBadge } from "./EventDetailParts";
import BottomSheet from "./BottomSheet";
import GatheringCard from "./GatheringCard";
import { GatheringShareSheet } from "./GatheringShare";
import InterestChips from "./InterestChips";
import Lucide, { type LucideName } from "./Lucide";
import MediaBadges from "./MediaBadges";
import PostCard from "./PostCard";
import PostComposer, { focusPostComposer } from "./PostComposer";
import ProfileSections from "./ProfileSections";
import ReachIcon from "./ReachIcon";
import SectionHeader from "./SectionHeader";
import TypePicture from "./TypePicture";
import "./ProjectOpen.css";

interface Props {
  project: Project;
  media: readonly PostMediaView[];
  posts: Post[];
  events: EventItem[];
  space?: SpaceItem;
  /** The button for older posts, when there are more. */
  older: ReactNode;
  /** Photos and videos from its posts, each opening the viewer; null without any. */
  gallery: ReactNode;
  onOpen: (kind: "profile" | "post" | "event" | "space", id: string) => void;
  onEdit: () => void;
  onReport: () => void;
}

const TABS: Record<string, { title: () => string; icon: LucideName }> = {
  posts: { title: () => t("common.posts"), icon: "layout-grid" },
  about: { title: () => t("events.projectAbout"), icon: "sparkles" },
  events: { title: () => t("common.events"), icon: "calendar" },
};

/**
 * An opened project in the refined design (docs/ui/refined, `PhProj`, `PadProj`, `MacProj`, and
 * `*ProjOwn` for your own). Like, Follow, Comments and Contributors are not here yet: nothing
 * stores them. Until comments exist, Share is the wide button.
 */
export default function ProjectOpen({ project, media, posts, events, space, older, gallery, onOpen, onEdit, onReport }: Props) {
  const [tab, setTab] = useState("posts");
  const [sharing, setSharing] = useState(false);
  const [posting, setPosting] = useState(false);
  const own = !!project.own || project.ownerId === demo.me.id;
  const cover = projectCover(project);
  const tint = useCoverTint(cover, project.interests);
  const people = projectPeople(project);
  const audience = project.audience && isAudienceKind(project.audience) ? project.audience : undefined;
  const place = project.body?.starts_at || project.body?.location ? mentionDetail(projectMention(project)) : "";
  const tabs = ["posts", "about", ...(events.length ? ["events"] : [])];
  const share = { icon: "share-2" as const, label: t("common.share"), onClick: () => setSharing(true) };

  return <div className="project-open" style={{ "--project-tint": tint } as React.CSSProperties} data-component="ProjectOpen">
    <header className="project-open-header">
      <div className="project-open-picture">
        {media[0]?.kind === "video"
          ? <video src={media[0].source || undefined} poster={cover} controls playsInline aria-label={t("events.projectVideo")} />
          : cover ? <img src={cover} alt="" /> : <TypePicture type={pictureType(project)} />}
        {cover ? <MediaBadges ai={project.ai} /> : null}
      </div>
      <h1>{project.title}</h1>
      {people.length || audience ? <div className="project-open-people">
        {people.length ? <button type="button" onClick={() => onOpen("profile", people[0].id)}>
          <span className="project-open-faces">{people.slice(0, 3).map((person) => <img key={person.id} src={avatarSrc(person)} alt="" />)}</span>
          <span>{peopleLine(people)}</span>
        </button> : null}
        {audience ? <span className="project-open-audience" title={t(AUDIENCE_BADGE[audience])}>
          <ReachIcon value={audience} size={18} /><span className="sr-only">{t(AUDIENCE_BADGE[audience])}</span>
        </span> : null}
      </div> : null}
      {project.status && project.status !== "published" ? <AudienceBadge event={{ audience: project.audience, status: project.status }} /> : null}
      {own
        ? <ActionRow start={project.body ? { icon: "pencil", label: t("events.editProject"), onClick: onEdit } : undefined}
            main={{ icon: "plus", label: t("composer.post"), onClick: () => setPosting(true) }} end={share} />
        : <ActionRow main={share} />}
    </header>
    <ProfileSections tabs={tabs} selected={tab} label={project.title} title={(id) => TABS[id].title()}
      icon={(id) => <Lucide name={TABS[id].icon} size={24} stroke={2.2} />} select={setTab}>
      {(id) => id === "posts" ? <div className="project-open-posts">
        {posts.map((post) => <PostCard key={post.id} post={post} onAuthor={(author) => onOpen("profile", author)} />)}
        {!posts.length ? <p className="empty">{t("events.noRelatedPosts")}</p> : null}
        {older}
      </div> : id === "events" ? <div className="project-open-events">
        {events.map((event) => <GatheringCard key={event.id} kind="event" item={event} onOpen={() => onOpen("event", event.id)} />)}
      </div> : <div className="project-open-about">
        {project.interests?.length ? <section>
          <SectionHeader icon="tag" level={2}>{t("interests.tags")}</SectionHeader>
          <InterestChips items={project.interests.map((key) => ({ key, private: false }))} mine={ownMatchKeys(demo.me)} />
        </section> : null}
        {project.description ? <section>
          <SectionHeader icon="text" level={2}>{t("events.fieldDescription")}</SectionHeader>
          <p className="project-open-text">{project.description}</p>
        </section> : null}
        {media.length > 1 ? <section>
          <SectionHeader icon="image" level={2}>{t("events.photosAndVideos")}</SectionHeader>
          <ul className="project-open-media">{media.slice(1).map((view, index) => <li key={index}><img src={view.feed || view.thumbnail} alt={view.kind === "video" ? t("events.video") : t("events.photo")} loading="lazy" /></li>)}</ul>
        </section> : null}
        {gallery ? <section aria-label={t("events.projectUpdates")}>
          <SectionHeader icon="image" level={2}>{t("events.projectUpdates")}</SectionHeader>
          {gallery}
        </section> : null}
        {project.links?.length ? <section>
          <SectionHeader icon="link" level={2}>{t("events.links")}</SectionHeader>
          <ul className="project-open-links">{project.links.map((link) => {
            const host = new URL(link.url).hostname.replace(/^www\./, "");
            return <li key={link.url}><a href={link.url} target="_blank" rel="noopener noreferrer nofollow" referrerPolicy="no-referrer">
              <span className="project-open-round"><Lucide name="globe" size={21} /></span>
              <span><strong>{link.label || host}</strong>{link.label ? <small>{host}</small> : null}</span>
              <Lucide name="external-link" size={18} />
            </a></li>;
          })}</ul>
        </section> : null}
        {place || space ? <section>
          <SectionHeader icon="map-pin" level={2}>{t(place ? "events.where" : "places.kindPlace")}</SectionHeader>
          {place ? <p className="project-open-text">{place}</p> : null}
          {space ? <GatheringCard kind="space" item={space} onOpen={() => onOpen("space", space.id)} /> : null}
        </section> : null}
        {project.body && !own ? <button type="button" className="button project-open-report" onClick={onReport}><Lucide name="flag" size={18} /> {t("events.reportProject")}</button> : null}
      </div>}
    </ProfileSections>
    {sharing ? <GatheringShareSheet kind="project" id={project.id} audience={project.audience ?? "public"} authorId={project.ownerId} own={own} onClose={() => setSharing(false)} /> : null}
    {posting ? createPortal(<BottomSheet heading={t("composer.post")} onClose={() => setPosting(false)}>
      <div ref={(node) => { if (node) requestAnimationFrame(() => focusPostComposer(node)); }}>
        <PostComposer shareReference={`\n\n${gatheringLink("project", project.id)}`} onPublished={() => setPosting(false)} />
      </div>
    </BottomSheet>, document.body) : null}
  </div>;
}
