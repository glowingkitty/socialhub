/** The fixture backend: the public demo's browser-local data (`demo.ts`), unchanged behaviour. */
import { deleteContact, demo, saveContact, saveDemo } from "../demo";
import { putPhoto } from "../photo-store";
import { fixtureQuota } from "../post-quota";
import { curatedFor, demoTagCheck, normalizeTag, splitInterests } from "../interests";
import { shareUrl } from "../share-link";
import { shortPostLink } from "../post-share-route";
import { demoShareToken } from "../shared-post";
import type { Backend, VerificationStatus } from "./types";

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
