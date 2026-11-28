/** The fixture backend: the public demo's browser-local data (`demo.ts`), unchanged behaviour. */
import { deleteContact, demo, saveContact, saveDemo } from "../demo";
import { putPhoto } from "../photo-store";
import { fixtureQuota } from "../post-quota";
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
