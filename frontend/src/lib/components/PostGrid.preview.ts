import { posts } from "#lib/fixtures";

export default {
  posts: [
    ...posts.filter((post) => post.id.startsWith("demo-post-") && post.image).slice(0, 7),
    posts.find((post) => post.id === "repair")!,
  ],
  onOpen: ({ id }: { id: string }) => document.dispatchEvent(new CustomEvent("preview-action", { detail: id })),
};

export const variants = { empty: { posts: [] } };

export const layout = "fill";
