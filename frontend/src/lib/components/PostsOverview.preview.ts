import { posts } from "#lib/fixtures";
export const layout = "fill";

export default {
  groups: [{ key: "Berlin", heading: { title: "Berlin", kicker: "Posts from close friends nearby" }, items: posts.slice(0, 10) }],
  grid: true,
  map: false,
  onCollapse: () => {},
  onOpen: (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail })),
  onAuthor: (detail: string) => document.dispatchEvent(new CustomEvent("preview-author", { detail })),
};

export const variants = { list: { grid: false }, empty: { groups: [] } };
