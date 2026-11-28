const onOpen = (id: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `open:${id}` }));
const at = new Date().toISOString();
export default {
  onOpen,
  preview: [
    { id: "n1", postId: "crafting", kind: "invited", title: null, createdAt: at, seen: false },
    { id: "n2", postId: "garden-afternoon", kind: "changed", title: null, createdAt: at, seen: false },
    { id: "n3", postId: "gone", kind: "cancelled", title: "Book swap", createdAt: at, seen: false },
  ],
};
export const variants = {
  cancelled: { onOpen, preview: [{ id: "n3", postId: "gone", kind: "cancelled", title: "Book swap", createdAt: at, seen: false }] },
};
