import { posts } from "#lib/fixtures";

export default {
  personId: "lena",
  name: "Lena",
  posts: posts.filter((post) => post.authorId === "lena"),
};

export const variants = {
  empty: { posts: [] },
  pinned: {
    posts: posts.filter((post) => post.authorId === "lena").map((post) =>
      post.id === "quiet-sunday" ? { ...post, profilePinnedAt: "2026-12-10T12:15:00Z" } : post),
  },
};
