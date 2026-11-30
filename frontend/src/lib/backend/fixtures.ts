/** The fixture backend: the public demo's browser-local data (`demo.ts`), unchanged behaviour. */
import { deleteContact, demo, saveContact, saveDemo } from "../demo";
import { putPhoto } from "../photo-store";
import { fixtureQuota } from "../post-quota";
import { curatedFor, demoTagCheck, normalizeTag, splitInterests } from "../interests";
import { shareUrl } from "../share-link";
import { shortPostLink } from "../post-share-route";
import { demoShareToken } from "../shared-post";
import { demoAppeal, demoCheck, demoHumanReview, demoReport, demoStanding, demoStrike, statement } from "../demo-moderation";
import type { Backend, VerificationStatus } from "./types";
import type { Comment } from "../types";

/** The demo's moderation check takes a moment, like the real one (so "Checking…" can be seen). */
const checking = () => new Promise((resolve) => setTimeout(resolve, 350));
const findPost = (id: string) => demo.posts.find((entry) => entry.id === id);
/** A post, or a comment under one (`parent`). */
function hideTarget(id: string, parent?: string) {
  if (parent) {
    const post = findPost(parent);
    if (post) post.comments = post.comments.filter((comment) => comment.id !== id);
  } else demo.posts = demo.posts.filter((entry) => entry.id !== id);
  saveDemo();
}

/** Demo profile verification: the liveness check runs for real, the result stays in this browser. */
const DEMO_VERIFICATION = "socialhub.demoVerification";
const YEAR_MS = 365 * 24 * 3600 * 1000;
function demoStatus(): VerificationStatus {
  try {
    const v = JSON.parse(localStorage.getItem(DEMO_VERIFICATION) ?? "null") as { verifiedAt: number } | null;
    if (!v) return { state: "none" };
    const expiresAt = v.verifiedAt + YEAR_MS;
    return expiresAt > Date.now() ? { state: "verified", verifiedAt: v.verifiedAt, expiresAt } : { state: "expired", expiresAt };
  } catch {
    return { state: "none" };
  }
}
import { fixtureEvents, fixtureProjects } from "../gatherings";

export const fixtureBackend: Backend = {
  mode: "fixtures",
  savedWhere: "in this browser",
  deletedWhere: "from this browser",
  contacts: {
    async save(draft, id) {
      const photoId = draft.photo ? await putPhoto(draft.photo) : draft.photoId;
      return saveContact({ ...draft, photo: undefined, photoId }, id);
    },
    async remove(id) {
      deleteContact(id);
    },
  },
  // Demo: a local stand-in for the guidelines check; the list is saved in this browser.
  interests: {
    publicAllowed: () => true,
    async check(tag) {
      const curated = curatedFor(tag);
      if (curated) return { ok: true, curated };
      const result = demoTagCheck(tag);
      return result.ok ? { ok: true, tag: normalizeTag(tag) } : result;
    },
    async save(list) {
      Object.assign(demo.me, splitInterests(list));
      saveDemo();
    },
  },
  verification: {
    mode: "demo",
    blocker: () => null,
    async status() { return demoStatus(); },
    // The demo has no private photo of you: there is nothing to compare the live face with.
    async privatePhoto() { return null; },
    async submit() {
      try { localStorage.setItem(DEMO_VERIFICATION, JSON.stringify({ verifiedAt: Date.now() })); } catch { /* private mode */ }
      return demoStatus();
    },
    async remove() {
      try { localStorage.removeItem(DEMO_VERIFICATION); } catch { /* private mode */ }
    },
  },
  events: fixtureEvents,
  projects: fixtureProjects,
  posts: {
    // The composer keeps adding fixture posts itself (PostsPage); nothing to send.
    async publish() { return undefined; },
    // Demo: the Free plan, counting the posts saved in this browser.
    async quota() { return fixtureQuota(demo.posts, demo.me.id); },
    // Demo: deleting and reporting only change this browser's sample data.
    async remove(post) {
      demo.posts = demo.posts.filter((entry) => entry.id !== post.id);
      saveDemo();
    },
    async report(target) {
      if (target.kind === "post") demo.posts = demo.posts.filter((entry) => entry.id !== target.id);
      saveDemo();
      return { restricted: false };
    },
    // Demo moderation (lib/demo-moderation.ts): a few fixed phrases stand in for the server's check.
    async reportPost(target, category, hide = false) {
      await checking();
      const answer = demoReport(target, category);
      if (hide) hideTarget(target.id, target.parent);
      return { ...answer, hidden: hide };
    },
    async requestHumanReview(reportId) { demoHumanReview(reportId); },
    // The sheet stays open after "Hide": the card leaves the list when it closes (PostCard, PostComments).
    async hide() {},
    async moderation() { return demoStanding(); },
    async edit(post, changes) {
      const text = changes.text ?? post.text;
      if (post.audience === "public") {
        await checking();
        const check = demoCheck(text);
        if (check.breaks) {
          // Never shown: the previous version stays, with a strike and the statement of reasons.
          const strikes = demoStrike(post.id, check.category, check.reason);
          const why = statement("not_published", check.category, check.reason, post.id);
          return { status: "blocked", applied: false, revision: post.revision ?? 0, statement: why,
            moderation: { outcome: "block", category: check.category, reason: check.reason, strikes, statement: why } };
        }
      }
      post.text = text;
      if (changes.location !== undefined) {
        if (changes.location) post.location = changes.location;
        else delete post.location;
      }
      post.revision = (post.revision ?? 0) + 1;
      post.editedAt = new Date().toISOString();
      saveDemo();
      return { status: "published", applied: true, revision: post.revision };
    },
    async reply(post, text) {
      const comment: Comment = { id: crypto.randomUUID(), author: demo.me.name, authorId: demo.me.id, text };
      if (post.audience !== "public") {
        post.comments.push(comment);
        saveDemo();
        return { id: comment.id, status: "published" };
      }
      // Public comments are checked before they appear (stricter spam rules: no self-promotion);
      // the comment list shows "Checking…" meanwhile and the reason if it is stopped.
      await checking();
      const check = demoCheck(text, "comment");
      if (check.breaks) {
        demoStrike(comment.id, check.category, check.reason);
        return { id: comment.id, status: "blocked", statement: statement("not_published", check.category, check.reason, comment.id) };
      }
      post.comments.push(comment);
      saveDemo();
      return { id: comment.id, status: "published" };
    },
    async deleteComment(post, comment) {
      post.comments = post.comments.filter((entry) => entry.id !== comment.id);
      saveDemo();
    },
    async appeal(postId) {
      demoAppeal(postId);
      const post = findPost(postId);
      if (post) {
        post.appeal = { status: "pending" };
        saveDemo();
      }
      return { status: "pending" };
    },
    async setPaidPartnership(postId, paid) {
      const post = findPost(postId);
      if (post) {
        post.paidPartnership = paid;
        saveDemo();
      }
      return { status: "published" };
    },
    // Demo: who can see a post and its share links live in this browser's sample data only.
    async changeAudience(post, audience) {
      post.audience = audience;
      if (audience === "public") delete post.sharedByLink;
      saveDemo();
      return { id: post.id, status: "published" };
    },
    async shareLink(post) {
      if (post.audience === "public") return shortPostLink(post.id);
      post.sharedByLink = true;
      saveDemo();
      // A sample key: the demo post never leaves this browser.
      return shareUrl(`/s/${demoShareToken(post.id)}`, "demo-sample-key");
    },
    async stopSharing(post) {
      delete post.sharedByLink;
      saveDemo();
    },
  },
};
