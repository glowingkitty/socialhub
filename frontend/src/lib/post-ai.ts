import type { Post } from "./types";

/**
 * AI-generated media labels. Real posts carry per-media labels from the server (`aiMedia`,
 * mapped in `backend/real.ts`); fixture posts only know `ai`, which describes their one image.
 */
export function mediaIsAi(post: Post, position: number): boolean {
  return post.aiMedia ? post.aiMedia.includes(position) : !!post.ai && position === 0;
}

export function postHasAi(post: Post): boolean {
  return post.aiMedia ? post.aiMedia.length > 0 : !!post.ai;
}

/** The disclosure line below the card's media. */
export function aiDisclosure(post: Post, total: number, video: boolean): string {
  const positions = post.aiMedia ?? (post.ai ? [0] : []);
  if (total <= 1) return `${video ? "Video" : "Image"} is AI generated`;
  if (positions.length >= total) return "All media is AI generated";
  if (positions.length === 1) return `Item ${positions[0] + 1} of ${total} is AI generated`;
  return `${positions.length} of ${total} items are AI generated`;
}
