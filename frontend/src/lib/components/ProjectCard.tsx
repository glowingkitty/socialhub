import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import MediaBadges, { AiLabel } from "./MediaBadges";
import "./ProjectCard.css";
import { AUDIENCE_BADGE } from "#lib/gatherings";
import { t } from "#lib/i18n";
import type { Project } from "#lib/types";
import { pictureSrc } from "#lib/media";
import { postMedia } from "#lib/demo-post-store";
import type { Post } from "#lib/types";
import { REFINED } from "#lib/refined";
import { mentionDetail, projectMention } from "#lib/chat-mentions";
import { avatarSrc } from "#lib/media";
import { peopleLine, projectCover, projectPeople } from "#lib/project-look";
import { pictureType } from "#lib/type-pictures";
import ReachIcon from "./ReachIcon";
import ItemCard from "./ItemCard";
import TypePicture from "./TypePicture";
interface Props {
  project: Project;
  onOpen: () => void;
}
export default function ProjectCard(props: Props) {
  useStore();
  const { project, onOpen } = props;
  if (REFINED) {
    const picture = projectCover(project);
    const people = projectPeople(project);
    const detail = project.body?.starts_at || project.body?.location ? mentionDetail(projectMention(project)) : "";
    return <ItemCard title={project.title} openLabel={t("events.viewProject", { title: project.title })} onOpen={onOpen}
      picture={picture ? <img src={picture} alt="" loading="lazy" decoding="async" /> : <TypePicture type={pictureType(project)} />}
      badges={picture && project.ai ? <AiLabel compact /> : undefined}
      meta={detail || project.description || undefined} faces={people.map((person) => avatarSrc(person))} people={peopleLine(people)}
      action={project.audience && isAudienceKind(project.audience) ? <span className="project-card-audience" title={t(AUDIENCE_BADGE[project.audience])}>
        <ReachIcon value={project.audience} size={18} /><span className="sr-only">{t(AUDIENCE_BADGE[project.audience])}</span></span> : undefined} />;
  }
  // Real and composed projects keep their media in the post media store.
  const cover = project.mediaCount ? postMedia({ id: project.id } as Post)[0]?.thumbnail : project.image ? pictureSrc(`project/${project.id}`, project.image) : undefined;
  return (
    <>
      <button
        onClick={onOpen}
        aria-label={t("events.viewProject", { title: project.title })}
        className={["project-card"].filter(Boolean).join(" ")}
        data-component="ProjectCard"
      >
        {cover ? <img src={cover} alt={""} data-component="ProjectCard" /> : <span className="project-card-blank" aria-hidden="true" />}
        {cover ? <MediaBadges ai={project.ai} /> : null}
        <span data-component="ProjectCard">
          <strong data-component="ProjectCard">{project.title}</strong>
          <small data-component="ProjectCard">
            {project.audience ? <>{isAudienceKind(project.audience) ? <AudienceIcon kind={project.audience} size={14} /> : null} {t(AUDIENCE_BADGE[project.audience])}</> : t("events.peopleMakingCount", { count: project.memberIds.length })}
          </small>
          <p data-component="ProjectCard">{project.description}</p>
        </span>
      </button>
    </>
  );
}
