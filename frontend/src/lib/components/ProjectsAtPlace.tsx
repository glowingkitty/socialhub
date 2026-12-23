import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import { demo } from "#lib/demo";
import { itemProjects } from "#lib/gatherings";
import { projectsAt } from "#lib/project-place";
import { openPanel } from "#lib/panels";
import { t } from "#lib/i18n";
import type { Project } from "#lib/types";
import ProjectCard from "./ProjectCard";
import SectionHeader from "./SectionHeader";

/**
 * The "Projects" section of a space or event page (owner, 23 Dec 2026; privacy-architecture.md
 * PA-34): public projects linked to it, plus met and close-friends projects this device can
 * already read whose sealed body names it. A past event keeps its projects. Nothing at all (no
 * heading, count or placeholder) when there are none. Apple counterpart: ProjectsAtPlaceSection.swift.
 */
export default function ProjectsAtPlace({ kind, id }: { kind: "space" | "event"; id: string }) {
  const [projects, setProjects] = useState<Project[]>([]);
  useEffect(() => {
    let live = true;
    const api = backend().projects;
    const load = api?.at
      ? api.at(kind, id)
      // The demo: composed projects by their body, sample projects by their fixture space.
      : Promise.resolve([...projectsAt(kind, id, [], [...itemProjects.values()]),
        ...(kind === "space" ? demo.projects.filter((p) => p.spaceId === id) : [])]);
    load.then((found) => { if (live) setProjects(found); }, () => { if (live) setProjects([]); });
    return () => { live = false; };
  }, [kind, id]);
  if (!projects.length) return null;
  return <section className="place-projects" data-component="ProjectsAtPlace" aria-label={t("spaces.projectsTitle")}>
    <SectionHeader glyph="projects">{t("spaces.projectsTitle")}</SectionHeader>
    {projects.map((project) => <ProjectCard key={project.id} project={project}
      onOpen={() => void openPanel({ kind: "project", id: project.id }, { preserveParent: true })} />)}
  </section>;
}
