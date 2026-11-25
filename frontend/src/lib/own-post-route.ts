import { goto } from "./router";

export const fixtureCommentPost = "my-workbench-update";

export function ownPostTarget(url: Pick<URL, "pathname" | "searchParams">) {
  const match = /^\/profile\/own\/posts\/([^/]+)\/?$/.exec(url.pathname);
  if (!match) return null;
  try {
    return { id: decodeURIComponent(match[1]), comments: url.searchParams.get("comments") === "1" };
  } catch {
    return null;
  }
}

export function ownPostHref(id: string, comments = false) {
  const url = new URL(location.href);
  url.pathname = "/profile/own/posts/" + encodeURIComponent(id);
  for (const key of ["panel", "person", "from", "compose", "view", "preset", "comments"]) url.searchParams.delete(key);
  if (comments) url.searchParams.set("comments", "1");
  if (!url.hash) url.hash = "posts";
  return url.pathname + url.search + url.hash;
}

export function openOwnPost(id: string) {
  const current = new URL(location.href);
  const ownPostBack = !!ownPostTarget(current) || current.searchParams.get("panel") === "profile:me" || current.hash === "#profile";
  return goto(ownPostHref(id), { reset: false, state: { ownPostBack } });
}

export function clearOwnPostTarget() {
  const url = new URL(location.href);
  if (!ownPostTarget(url)) return;
  url.pathname = "/";
  url.searchParams.delete("comments");
  url.searchParams.set("panel", "profile:me");
  void goto(url, { replace: true, reset: false, state: history.state ?? {} });
}
