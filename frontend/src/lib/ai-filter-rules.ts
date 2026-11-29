/** The "Hide AI-generated media" rules, without any app state (lib/ai-filter.ts). */
import { postHasAi } from "./post-ai";
import type { Post } from "./types";

/** Posts with AI-labelled media (only labels the server attached; nothing is guessed). */
export const hasAiMedia = (post: Post) => postHasAi(post);

/** Split posts for the filter: the ones to show and how many were hidden. */
export function withoutAiMedia<T extends Post>(posts: T[], hide: boolean): { kept: T[]; hidden: number } {
  if (!hide) return { kept: posts, hidden: 0 };
  const kept = posts.filter((post) => !hasAiMedia(post));
  return { kept, hidden: posts.length - kept.length };
}

export function hiddenAiText(count: number) {
  return `${count} ${count === 1 ? "post" : "posts"} with AI media hidden`;
}
