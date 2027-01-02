import { GATHERING_FIXTURES } from "./mode";
import { setContactBackground } from "../demo";
/** The fixture backend: the public demo's browser-local data (`demo.ts`), unchanged behaviour. */
import { deleteContact, demo, saveContact, saveDemo } from "../demo";
import { putPhoto } from "../photo-store";
import { fixtureQuota } from "../post-quota";
import { demoPlan, fixtureBilling } from "../billing";
import { curatedFor, demoTagCheck, normalizeTag, splitInterests } from "../interests";
import { shareUrl } from "../share-link";
import { profileLinkUrl } from "../profile-link";
import { demoRejected, rejectDemoRequest, restoreDemoRequest } from "../demo-requests";
import { shortPostLink } from "../post-share-route";
import { demoShareToken } from "../shared-post";
import { demoResolveShortLink, demoShortCode } from "../short-link";
import { demoAppeal, demoCheck, demoHumanReview, demoReport, demoReportReceipt, demoAttempt, demoFreezeReview, demoNoticesSeen, demoStanding, statement } from "../demo-moderation";
import { t } from "#lib/i18n";
import type { Backend } from "./types";
import { testProfileBackgrounds, testProfileImages, testProfileMediaEnabled } from "./test-profile-media";
import type { Comment, PostPollResults } from "../types";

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

import { fixtureEvents, fixtureProjects } from "../gatherings";
import { demoCheckins } from "../demo-checkins";
import { demoAppLockPin, demoConfirmed, demoSecurity } from "../demo-security";
import { demoHistory } from "../demo-history";
import { fixtureProfilePictures } from "../profile-pictures";

/** The demo's invite link version and email setting (this page only). */
let demoEmail = "you@example.org";
const demoInvite = { version: 1, email: true };
export const fixtureBackend: Backend = {
  mode: "fixtures",
  // The demo shows the plans (Plus on the launch promo, `?demo-plan=free` for a Free account);
  // paying needs an account on the real backend.
  billing: {
    status: async () => fixtureBilling(demoPlan()),
    checkout: async () => { throw new Error("billing_unavailable"); },
    portal: async () => { throw new Error("billing_unavailable"); },
    finish: async () => fixtureBilling(demoPlan()),
    welcomeSeen: async () => {},
  },
  security: demoSecurity,
  // Changes only this page's state; the login check is the demo's own (any six digits).
  account: {
    email: async () => demoEmail,
    async checkUsername(name) {
      const available = !demo.people.some((person) => person.handle.replace(/^@/, "") === name);
      return { valid: true, available, suggestions: available ? [] : [`${name}_2`] };
    },
    async changeUsername(name) { demo.me.handle = `@${name}`; },
    async sendEmailCode() {
      demoConfirmed();
      return { verification_id: "demo" };
    },
    async changeEmail(email, _id, code) {
      demoConfirmed();
      if (!/^\d{6}$/.test(code)) throw new Error("403: invalid_verification");
      demoEmail = email;
    },
    async ask() {
      await checking();
      return { id: crypto.randomUUID() };
    },
  },
  history: demoHistory,
  appLockPin: demoAppLockPin,
  // Test builds only: specs may stand in for the real profile picture and background uploads.
  get profileImages() { return testProfileMediaEnabled() ? testProfileImages : undefined; },
  // Likes and past pictures in this browser (generated pictures for demo people).
  get profilePictures() { return fixtureProfilePictures; },
  get profileBackgrounds() { return testProfileMediaEnabled() ? testProfileBackgrounds : undefined; },
  savedWhere: "in this browser",
  deletedWhere: "from this browser",
  // The demo sends nothing: it answers like the server (docs/specs/removal-requests.md).
  async removalRequest() {
    await checking();
    const id = crypto.randomUUID();
    return { id, status: "received", message: t("privacy.removalReceived", { id }) };
  },
  // Demo short links: a deterministic code per item, looked up in this browser's sample data.
  shortLinks: {
    async create(kind, id) { return demoShortCode(kind, id); },
    async resolve(code) { return demoResolveShortLink(code); },
  },
  // Demo profile link on a reserved example domain (docs/specs/profile-links.md).
  profileLinks: {
    available: () => true,
    async own(reset = false) {
      if (reset) demoInvite.version += 1;
      const code = `demo${String(demoInvite.version).padStart(39, "0")}`;
      return profileLinkUrl({ id: "~me", code, fingerprint: "" }, "https://socialhub.example");
    },
    async chat() {
      throw new Error(t("errors.profileLinksLiveOnly"));
    },
    async met() {
    },
  },
  // Requests are fixtures (lib/demo-requests.ts).
  invites: {
    available: () => true,
    async reject(id) {
      rejectDemoRequest(id);
    },
    async restore(id) {
      restoreDemoRequest(id);
    },
    async rejected() {
      return demoRejected();
    },
    async email() {
      return { connectionRequests: demoInvite.email, nativeApp: false };
    },
    async setEmail(on) {
      demoInvite.email = on;
      return { connectionRequests: on, nativeApp: false };
    },
  },
  contacts: {
    async setBackground(id, file) {
      setContactBackground(id, file ? await putPhoto(file) : undefined);
    },
    async save(draft, id) {
      const photoId = draft.photo ? await putPhoto(draft.photo) : draft.photoId;
      return saveContact({ ...draft, photo: undefined, photoId }, id);
    },
    async importLocal(draft, id) {
      return this.save(draft, id);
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
  events: GATHERING_FIXTURES ? fixtureEvents : undefined,
  checkins: demoCheckins,
  projects: fixtureProjects,
  posts: {
    async poll(id): Promise<PostPollResults> {
      const post = demo.posts.find((item) => item.id === id);
      if (!post?.poll) throw new Error("poll_unavailable");
      const answers = post.localPollAnswers ?? null;
      const totals = post.poll.questions.map((question, index) => question.options.map((_, option) => Number(answers?.[index] === option)));
      return { answers, totals };
    },
    async voteInPoll(id, answers) {
      const post = demo.posts.find((item) => item.id === id);
      if (!post?.poll) throw new Error("poll_unavailable");
      post.localPollAnswers = answers;
      saveDemo();
      return fixtureBackend.posts.poll!(id);
    },
    // The composer keeps adding fixture posts itself (PostsPage); nothing to send.
    async publish() { return undefined; },
    // Demo: the Free plan, counting the posts saved in this browser.
    async quota() {
      const billing = fixtureBilling(demoPlan());
      const plan = billing.catalog.plans.find((p) => p.id === billing.plan);
      return fixtureQuota(demo.posts, demo.me.id, new Date(), plan && {
        id: plan.id, promo_until: billing.promo_until, publishes: billing.publishes, limits: plan.limits,
      });
    },
    async setProfilePin(id, pinned) {
      const post = demo.posts.find((entry) => entry.id === id && entry.authorId === demo.me.id);
      if (!post || (post.status && post.status !== "published")) throw new Error("Post unavailable");
      post.profilePinnedAt = pinned ? post.profilePinnedAt ?? new Date().toISOString() : undefined;
      saveDemo();
      return post.profilePinnedAt ?? null;
    },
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
    async postReportReceipt(target) { return demoReportReceipt(target); },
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
    async freezeReview() { demoFreezeReview(); },
    async noticesSeen(ids) { demoNoticesSeen(ids); },
    async editHistory(post) { return post.previousVersions ?? []; },
    async edit(post, changes) {
      const text = changes.text ?? post.text;
      if (post.audience === "public") {
        await checking();
        const check = demoCheck(text);
        if (check.breaks) {
          // Never shown: the previous version stays, with the statement of reasons. A rejected
          // attempt counts only when repeated (or a threat): demoAttempt.
          const strike = demoAttempt(post.id, check.category, check.reason);
          const why = statement("not_published", check.category, check.reason, post.id);
          return { status: "blocked", applied: false, revision: post.revision ?? 0, statement: why,
            moderation: { outcome: "block", category: check.category, reason: check.reason, statement: why, flagged: { text: true, media: [] }, attempt: { strike } } };
        }
      }
      post.previousVersions = [{
        revision: post.revision ?? 0,
        createdAt: post.editedAt ?? post.createdAt ?? new Date().toISOString(),
        text: post.text,
        place: post.location?.label,
      }, ...(post.previousVersions ?? [])];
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
        demoAttempt(comment.id, check.category, check.reason);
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
