import type { Person, Post } from "#lib/types";

const person: Person = {
  id: "public-preview:example", name: "Robin Example", handle: "robin", location: "Berlin",
  tagline: "", about: "", avatar: "", cover: "", connected: false, following: false, mutual: 0, interests: [],
};
const post: Post = {
  id: "guest-example", authorId: person.id, text: "Last week’s gallery opening", createdAt: "2026-11-17T10:00:00Z",
  time: "17 Nov", audience: "public", liked: false, likes: 0, comments: [],
};

export default {
  person,
  onBack: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "back" })),
  loadPosts: async () => [post],
};
export const variants = {
  empty: { loadPosts: async () => [] },
  unavailable: { loadPosts: async () => { throw new Error("offline"); } },
};
