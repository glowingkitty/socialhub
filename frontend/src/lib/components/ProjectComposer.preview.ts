const onClose = () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" }));
export default { onClose, preview: {} };
export const variants = {
  editing: { onClose, preview: {}, project: { id: "preview-project", title: "Community garden", description: "Raised beds for everyone.", image: "", memberIds: ["me"], spaceId: "", own: true, audience: "met" as const,
    body: { title: "Community garden", text: "Raised beds for everyone.", links: [{ url: "https://example.org/garden", label: "Plan" }] } } },
  error: { onClose, preview: { error: "Links have to start with https://." } },
};
