import { projects } from "#lib/fixtures";

export default {
  projectId: projects[0].id,
  onBack: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "back" })),
  onOpen: (kind: string, id: string) =>
    document.dispatchEvent(new CustomEvent("preview-action", { detail: `${kind}:${id}` })),
};

export const variants = {
  garden: { projectId: projects[1].id },
  missing: { projectId: "missing" },
};
