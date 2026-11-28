/** The fixture backend: the public demo's browser-local data (`demo.ts`), unchanged behaviour. */
import { deleteContact, demo, saveContact, saveDemo } from "../demo";
import { putPhoto } from "../photo-store";
import { fixtureQuota } from "../post-quota";
import { curatedFor, demoTagCheck, normalizeTag, splitInterests } from "../interests";
import type { Backend } from "./types";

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
  },
};
