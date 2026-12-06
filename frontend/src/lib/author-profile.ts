import { demo, saveDemo } from "./demo";
import { openPanel } from "./panels";

/**
 * A post author's picture or name opens that person's profile on its Posts tab, not the post
 * (owner request, 6 Dec 2026): the feed, the latest-post row, profiles and post detail. Own posts
 * open your own profile ("me").
 * Native: AppModel.openPostAuthor (Apple), WatchRoute.person/profile (Watch).
 */
export function authorProfileId(authorId: string): string {
  return authorId === "me" || authorId === demo.me.id ? "me" : authorId;
}

export function openAuthorPosts(authorId: string, options?: { preserveParent?: boolean }) {
  const id = authorProfileId(authorId);
  if (demo.profileTabs[id] !== "Posts") {
    demo.profileTabs[id] = "Posts";
    saveDemo();
  }
  return openPanel({ kind: "profile", id }, options);
}
