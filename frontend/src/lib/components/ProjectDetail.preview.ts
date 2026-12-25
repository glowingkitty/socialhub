import { projects } from "#lib/fixtures";
import { itemProjects } from "#lib/gatherings";

itemProjects.set("preview-own", { ...projects[2], id: "preview-own", own: true, ownerId: "me", audience: "met", memberIds: ["me"], spaceId: "", eventIds: [], interests: ["illustration"],
  links: [{ url: "https://example.org/prompts", label: "Prompts of the month" }],
  body: { title: projects[2].title, text: projects[2].description, location: "The Open Studio", links: [{ url: "https://example.org/prompts", label: "Prompts of the month" }] } });

export default {
  projectId: projects[0].id,
  onBack: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "back" })),
  onOpen: (kind: string, id: string) =>
    document.dispatchEvent(new CustomEvent("preview-action", { detail: `${kind}:${id}` })),
};

export const variants = {
  garden: { projectId: projects[1].id },
  art: { projectId: projects[2].id },
  own: { projectId: "preview-own" },
  missing: { projectId: "missing" },
};
