/**
 * A post opened by share link appears at the top of the Posts feed (owner request, 29 Nov 2026):
 * under the composer, above "Your latest post", highlighted briefly, with the normal feed below.
 * It is pinned for this visit only (memory, never saved into the feed); guests and people without
 * an account see it too. The key came from the URL fragment and stays on this device
 * (lib/share-link.ts).
 */
import { sharedLink } from "./share-link";
import { openSharedPost } from "./shared-post";
import { observable } from "./store";
import type { Person, Post } from "./types";

export const HIGHLIGHT_MS = 2600;

export const sharedVisit = observable({
  phase: "none" as "none" | "loading" | "ready" | "expired",
  post: null as Post | null,
  author: null as Person | null,
  highlight: false,
});

let started = false;

/** Open the share link this page came with (once per visit). */
export function startSharedVisit() {
  const link = sharedLink();
  if (!link || started) return;
  started = true;
  sharedVisit.phase = "loading";
  void openSharedPost(link.token, link.key)
    .catch(() => null)
    .then((shared) => {
      if (!shared) {
        sharedVisit.phase = "expired";
        return;
      }
      sharedVisit.post = shared.post;
      sharedVisit.author = shared.author;
      sharedVisit.phase = "ready";
      sharedVisit.highlight = true;
      setTimeout(() => { sharedVisit.highlight = false; }, HIGHLIGHT_MS);
    });
}

export function dismissSharedVisit() {
  sharedVisit.phase = "none";
  sharedVisit.post = null;
  sharedVisit.author = null;
}
