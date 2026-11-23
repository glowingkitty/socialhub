import { posts } from "#lib/fixtures";

export default {
  personId: "lena",
  name: "Lena",
  posts: posts.filter((post) => post.authorId === "lena"),
};

export const variants = { empty: { posts: [] } };
