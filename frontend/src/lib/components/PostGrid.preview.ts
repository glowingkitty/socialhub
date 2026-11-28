import { posts } from "#lib/fixtures";
import { aiMixedPost, aiPhotosPost, aiVideoPost, photosPost } from "./post-preview-media";

const onOpen = ({ id }: { id: string }) => document.dispatchEvent(new CustomEvent("preview-action", { detail: id }));

export default {
  posts: [
    ...posts.filter((post) => post.id.startsWith("demo-post-") && post.image).slice(0, 7),
    posts.find((post) => post.id === "repair")!,
  ],
  onOpen,
};

export const variants = {
  empty: { posts: [] },
  /** AI labels next to the photo-count and video badges (icon-only on tiles). */
  ai: { posts: [aiPhotosPost(), aiVideoPost(), aiMixedPost(), photosPost(), { ...structuredClone(posts.find((post) => post.image)!), id: "preview-ai-single", ai: true }] },
};

export const layout = "fill";
