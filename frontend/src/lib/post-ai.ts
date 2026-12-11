import type { Post } from "./types";
import { t } from "./i18n";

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
  if (total <= 1) return t(video ? "posts.aiDisclosureVideo" : "posts.aiDisclosureImage");
  if (positions.length >= total) return t("posts.aiDisclosureAll");
  if (positions.length === 1) return t("posts.aiDisclosureItem", { number: positions[0] + 1, total });
  return t("posts.aiDisclosureSome", { count: positions.length, total });
}
