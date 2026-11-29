/**
 * A post opened by share link (owner decision, 29 Nov 2026) opens its AUTHOR'S profile, Posts
 * tab: the shared post pinned at the top (highlighted briefly), then the author's other posts
 * this viewer may see (guests and people not connected: only public posts). Back goes to the
 * Posts section. The pin is for this visit only (memory, never saved); guests and people
 * without an account get it too. The key came from the URL fragment and stays on this device
 * (lib/share-link.ts). A link that no longer works shows a note at the top of the Posts feed.
 */
import { visitPeople, personById, demo } from "./demo";
import { placeholderAvatar } from "./contact-cards";
import { profileViewsOf } from "./floating";
import { openPanel } from "./panels";
import { sharedLink } from "./share-link";
import { openSharedPost } from "./shared-post";
import { observable } from "./store";
import type { Person, Post } from "./types";

export const HIGHLIGHT_MS = 2600;

export const sharedVisit = observable({
  phase: "none" as "none" | "loading" | "ready" | "expired",
  post: null as Post | null,
  author: null as Person | null,
  /** The author's profile this visit pins the post on. */
  authorId: "",
  sourceId: "",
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
      if (!shared || !shared.authorId) {
        sharedVisit.phase = "expired";
        return;
      }
      const authorId = shared.authorId;
      // An author this device doesn't know yet: known by their username for this visit only.
      if (authorId !== "me" && !demo.people.some((person) => person.id === authorId) && personById(authorId).id !== authorId) {
        const name = shared.author.name;
        visitPeople.set(authorId, {
          id: authorId, name, handle: name, avatar: placeholderAvatar(name), location: "", tagline: "", about: "",
          cover: "", connected: false, following: false, mutual: 0, interests: [],
        } as Person);
      }
      sharedVisit.post = shared.post;
      sharedVisit.author = shared.author;
      sharedVisit.authorId = authorId;
      sharedVisit.sourceId = shared.sourceId ?? "";
      sharedVisit.phase = "ready";
      sharedVisit.highlight = true;
      setTimeout(() => { sharedVisit.highlight = false; }, HIGHLIGHT_MS);
      // The profile's Posts tab as a list, so the pinned post is first.
      const view = profileViewsOf(authorId).posts;
      view.map = false;
      view.grid = false;
      void openPanel({ kind: "profile", id: authorId });
    });
}

export function dismissSharedVisit() {
  sharedVisit.phase = "none";
  sharedVisit.post = null;
  sharedVisit.author = null;
  sharedVisit.authorId = "";
}

/** The pinned shared post for this person's profile, if this visit has one. */
export function sharedVisitFor(personId: string) {
  return sharedVisit.phase === "ready" && sharedVisit.authorId === personId ? sharedVisit : null;
}
