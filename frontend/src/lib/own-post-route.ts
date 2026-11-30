import { goto } from "./router";

export const fixtureCommentPost = "my-workbench-update";

export function ownPostTarget(url: Pick<URL, "pathname" | "searchParams">) {
  const match = /^\/profile\/own\/posts\/([^/]+)\/?$/.exec(url.pathname);
  if (!match) return null;
  try {
    // `notice`: opened from a hidden-post notice (email, push or in-app): the post is pinned on top.
    return { id: decodeURIComponent(match[1]), comments: url.searchParams.get("comments") !== "0", notice: url.searchParams.get("notice") };
  } catch {
    return null;
  }
}

export function ownPostHref(id: string, comments = false) {
  const url = new URL(location.href);
  url.pathname = "/profile/own/posts/" + encodeURIComponent(id);
  for (const key of ["panel", "person", "from", "compose", "view", "preset", "comments", "notice"]) url.searchParams.delete(key);
  if (comments) url.searchParams.set("comments", "1");
  if (!url.hash) url.hash = "posts";
  return url.pathname + url.search + url.hash;
}

export function clearOwnPostTarget() {
  const url = new URL(location.href);
  if (!ownPostTarget(url)) return;
  url.pathname = "/";
  url.searchParams.delete("comments");
  url.searchParams.delete("notice");
  url.searchParams.set("panel", "profile:me");
  void goto(url, { replace: true, reset: false, state: history.state ?? {} });
}

/** Own profile, Posts tab, scrolled to this post with its comments closed ("Show my older posts"). */
export function olderOwnPostsHref(id: string) {
  const url = new URL(ownPostHref(id), location.href);
  url.searchParams.set("comments", "0");
  return url.pathname + url.search + url.hash;
}
