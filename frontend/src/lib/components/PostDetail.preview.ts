import { posts } from "#lib/fixtures";

export default {
  post: posts.find((post) => post.image),
  onBack: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "back" })),
  onAuthor: (id: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail: id })),
};

export const variants = { unavailable: { post: undefined } };
