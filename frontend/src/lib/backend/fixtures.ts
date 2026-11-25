/** The fixture backend: the public demo's browser-local data (`demo.ts`), unchanged behaviour. */
import { deleteContact, saveContact } from "../demo";
import { putPhoto } from "../photo-store";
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
  },
};
