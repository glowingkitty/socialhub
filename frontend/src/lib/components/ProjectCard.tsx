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
import MediaBadges from "./MediaBadges";
import "./ProjectCard.css";
import { AUDIENCE_BADGE } from "#lib/gatherings";
import type { Project } from "#lib/types";
import { pictureSrc } from "#lib/media";
import { postMedia } from "#lib/demo-post-store";
import type { Post } from "#lib/types";
interface Props {
  project: Project;
  onOpen: () => void;
}
export default function ProjectCard(props: Props) {
  useStore();
  const { project, onOpen } = props;
  // Real and composed projects keep their media in the post media store.
  const cover = project.mediaCount ? postMedia({ id: project.id } as Post)[0]?.thumbnail : project.image ? pictureSrc(`project/${project.id}`, project.image) : undefined;
  return (
    <>
      <button
        onClick={onOpen}
        aria-label={`View project ${project.title}`}
        className={["project-card"].filter(Boolean).join(" ")}
        data-component="ProjectCard"
      >
        {cover ? <img src={cover} alt={""} data-component="ProjectCard" /> : <span className="project-card-blank" aria-hidden="true" />}
        {cover ? <MediaBadges ai={project.ai} /> : null}
        <span data-component="ProjectCard">
          <strong data-component="ProjectCard">{project.title}</strong>
          <small data-component="ProjectCard">
            {project.audience ? <>{isAudienceKind(project.audience) ? <AudienceIcon kind={project.audience} size={14} /> : null} {AUDIENCE_BADGE[project.audience]}</> : `${project.memberIds.length} people making together`}
          </small>
          <p data-component="ProjectCard">{project.description}</p>
        </span>
      </button>
    </>
  );
}
