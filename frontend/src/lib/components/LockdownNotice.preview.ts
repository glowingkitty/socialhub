export default { reason: "project", onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" })) };
export const variants = { comment: { reason: "comment" }, like: { reason: "like" }, picture: { reason: "picture" }, post: { reason: "post" }, request: { reason: "request" } };
