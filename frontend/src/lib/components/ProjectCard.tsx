import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./ProjectCard.css";
import type { Project } from "#lib/types";
import { pictureSrc } from "#lib/media";
interface Props {
  project: Project;
  onOpen: () => void;
}
export default function ProjectCard(props: Props) {
  useStore();
  const { project, onOpen } = props;
  return (
    <>
      <button
        onClick={onOpen}
        aria-label={`View project ${project.title}`}
        className={["project-card"].filter(Boolean).join(" ")}
        data-component="ProjectCard"
      >
        <img src={pictureSrc(`project/${project.id}`, project.image)} alt={""} data-component="ProjectCard" />
        <span data-component="ProjectCard">
          <strong data-component="ProjectCard">{project.title}</strong>
          <small data-component="ProjectCard">
            {project.memberIds.length} people making together
          </small>
          <p data-component="ProjectCard">{project.description}</p>
        </span>
      </button>
    </>
  );
}
