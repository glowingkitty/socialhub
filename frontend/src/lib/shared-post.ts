/**
 * Opening a post shared by link (`/s/<token>#k=<key>`, lib/share-link.ts). The real backend
 * fetches the ciphertext and decrypts it in the core on this device; the fixture demo looks the
 * sample post up in this browser. The view never says who the post was shared with.
 */
import { backend } from "./backend";
import { demo } from "./demo";
import { generatedAvatarSrc } from "./generated-avatar";
import type { Person, Post } from "./types";

export interface SharedPost {
  post: Post;
  author: Person;
  /** The author as an app person id ("me", "acct:<id>" or a fixture id): their profile opens. */
  authorId?: string;
  /** The post's own id (to leave it out of the author's list where it shows pinned). */
  sourceId?: string;
}

/** Demo share links name the sample post (there is no server to issue a token). */
export function demoShareToken(postId: string): string {
  return `demo_${postId.replace(/[^A-Za-z0-9-]/g, "-")}`.padEnd(16, "_");
}

function demoOpen(token: string, key: string | null): SharedPost | null {
  if (!key || !token.startsWith("demo_")) return null;
  const id = token.slice(5).replace(/_+$/, "");
  const post = demo.posts.find((entry) => entry.id.replace(/[^A-Za-z0-9-]/g, "-") === id);
  if (!post || !post.sharedByLink || post.audience === "public") return null;
  const person = post.authorId === demo.me.id ? demo.me : demo.people.find((entry) => entry.id === post.authorId);
  if (!person) return null;
  return { post: viewOf(post), author: { ...person, id: `shared:${person.id}` }, authorId: person.id, sourceId: post.id };
}

/** The post as a link viewer sees it: no audience, no likes or comments, nothing of the account. */
export function viewOf(post: Post): Post {
  return {
    id: post.id, authorId: "shared", text: post.text, time: post.time, createdAt: post.createdAt,
    audience: "public", liked: false, likes: 0, comments: [],
    editedAt: post.editedAt, previousVersions: post.previousVersions,
    ...(post.image ? { image: post.image, imageAlt: post.imageAlt, mediaLayout: post.mediaLayout } : {}),
    ...(post.video ? { video: post.video } : {}),
    ...(post.location ? { location: post.location } : {}),
    ...(post.ai ? { ai: post.ai, aiMedia: post.aiMedia } : {}),
  } as Post;
}

/** The author of a post opened from a link: their generated avatar when the link names them. */
export function sharedAuthor(name: string, authorId?: string): Person {
  return {
    id: "shared", name, handle: `@${name}`, avatar: authorId ? generatedAvatarSrc(authorId) : "", location: "", tagline: "", about: "",
    cover: "", connected: false, following: false, mutual: 0, interests: [],
  } as unknown as Person;
}

/** null: the link is expired, was stopped, or arrived without its key. */
export async function openSharedPost(token: string, key: string | null): Promise<SharedPost | null> {
  const open = backend().posts.openShared;
  if (!open) return demoOpen(token, key);
  if (!key) return null;
  return open(token, key);
}
