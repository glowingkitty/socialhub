/**
 * Posts, events, spaces and projects shared into a chat (docs/specs/chat-shared-items.md).
 *
 * Sharing sends the item's link as the text and a reference with a minimal snapshot inside the
 * encrypted message. The card is built on the recipient's device: the real backend asks the core
 * (`shared_post`), which opens the post only with the reader's audience key; the demo looks the
 * post up in this browser with the same audience rule as the feed.
 */
import { useEffect, useState } from "react";
import { backend } from "./backend";
import { REAL_BACKEND } from "./backend/mode";
import { eventMention, projectMention, spaceMention } from "./chat-mentions";
import { canViewPost } from "./circles";
import { itemProjects } from "./gatherings";
import { demo, personById } from "./demo";
import { fillerPostById } from "./demo-filler";
import { postMedia } from "./demo-post-store";
import { postHasAi } from "./post-ai";
import { locationText } from "./post-location";
import { gatheringSnapshot, hasSnapshot, MAX_EXCERPT, sharedFromLink } from "./shared-item-wire";
import type { Message, Person, Post, SharedItem } from "./types";

export { gatheringSnapshot, hasSnapshot, MAX_EXCERPT, needsShowMore, sharedFromLink, sharedFromWire, wireShared } from "./shared-item-wire";

/** The reference a share sends for a post: met and close-friends posts carry no content. */
export function postSnapshot(post: Post, author: Person | undefined): SharedItem {
  const audience = post.audience;
  const base = {
    kind: "post" as const, id: post.id, audience,
    ...(author?.name ? { author: author.name } : {}),
    ...(author?.id && /^[A-Za-z0-9:_.-]{1,128}$/.test(author.id) ? { authorId: author.id } : {}),
    ...(post.createdAt ? { createdAt: post.createdAt } : {}),
  };
  if (audience !== "public") return base;
  const media = postMedia(post);
  const count = media.length || (post.image ? 1 : 0) + (post.video && !post.image ? 1 : 0);
  const video = media[0]?.kind === "video" || (!media.length && !!post.video);
  return {
    ...base,
    ...(post.text.trim() ? { text: [...post.text.trim()].slice(0, MAX_EXCERPT).join("") } : {}),
    ...(post.location ? { location: locationText(post.location) } : {}),
    ...(count ? { mediaCount: count, mediaKind: video ? "video" as const : "image" as const } : {}),
    ...(postHasAi(post) ? { ai: true } : {}),
  };
}

/** An event, space or project's reference, with the snapshot from this device's lists. */
export function gatheringShared(kind: "event" | "space" | "project", id: string): SharedItem {
  const mention = kind === "event" ? (() => { const event = demo.events.find((entry) => entry.id === id); return event && eventMention(event); })()
    : kind === "space" ? (() => { const space = demo.spaces.find((entry) => entry.id === id); return space && spaceMention(space); })()
    : (() => { const project = itemProjects.get(id) ?? demo.projects.find((entry) => entry.id === id); return project && projectMention(project); })();
  return gatheringSnapshot(kind, id, mention?.name, mention?.startsAt, mention?.area);
}

/** What a bubble shows as a card: the reference, else a bare link of this app. */
export function messageShared(message: Pick<Message, "shared" | "text" | "deleted" | "sticker" | "attachment" | "media">): SharedItem | undefined {
  if (message.deleted || message.sticker || message.attachment || message.media?.length) return undefined;
  return message.shared ?? sharedFromLink(message.text);
}

export type SharedPostState =
  | { state: "loading" }
  | { state: "available"; post: Post; author: Person }
  | { state: "deleted" }
  | { state: "unavailable" }
  /** The post couldn't be asked for (offline): the card keeps the snapshot. */
  | { state: "offline" };

/** Demo: the post as this browser has it, with the feed's audience rule. */
export function demoSharedPost(item: Extract<SharedItem, { kind: "post" }>): SharedPostState {
  const post = demo.posts.find(({ id }) => id === item.id) ?? fillerPostById(item.id);
  if (!post) return hasSnapshot(item) ? { state: "deleted" } : { state: "unavailable" };
  const author = post.authorId === demo.me.id ? demo.me : personById(post.authorId);
  if (!author || !canViewPost(post, author, demo.me.id)) return { state: "unavailable" };
  return { state: "available", post, author };
}

const cache = new Map<string, SharedPostState>();

/** The post behind a shared reference, as this reader may see it now (refreshed on each mount). */
export function useSharedPost(item: Extract<SharedItem, { kind: "post" }>): SharedPostState {
  const lookup = backend().posts.sharedPost;
  const [state, setState] = useState<SharedPostState>(() =>
    !REAL_BACKEND || !lookup ? demoSharedPost(item) : cache.get(item.id) ?? { state: "loading" });
  useEffect(() => {
    if (!REAL_BACKEND || !lookup) {
      setState(demoSharedPost(item));
      return;
    }
    let live = true;
    lookup(item.id).then((next) => {
      cache.set(item.id, next);
      if (live) setState(next);
    }, () => {
      if (live) setState((previous) => previous.state === "loading" ? { state: "offline" } : previous);
    });
    return () => { live = false; };
  }, [item.id, lookup, demo.posts.length]);
  return state;
}

