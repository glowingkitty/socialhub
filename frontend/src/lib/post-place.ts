/**
 * Tapping a post's place shows it on the map of the SAME list it was tapped in (owner report,
 * 29 Nov 2026): the Posts feed uses the Posts map; a profile's Posts tab switches that tab to its
 * own map and stays on the profile. The map centres on the post with its pin highlighted (and
 * its excerpt open), the list's other pins around it; closing the map brings the list back with
 * the post in view. Place names: post-place-name.ts.
 */
import { createContext } from "react";
import { goto } from "./router";
import { observable } from "./store";
import { sectionHref } from "./navigation";
import { profileViewsOf, setMapView } from "./floating";
import { clearOwnPostTarget } from "./own-post-route";
import type { Post } from "./types";
export { GENERIC_SPOT, nameSpot, placeText } from "./post-place-name";

/** Which list a post card belongs to: the Posts feed, or one person's profile Posts tab. */
export type PostListScope = "feed" | `profile:${string}`;
export const PostListScopeContext = createContext<PostListScope>("feed");
/** Posts shown as everyone sees them (your own profile's public view): no author-only icons. */
export const PostsAsPublicContext = createContext(false);

/** The post whose spot a list's map shows (set by tapping a post's place). */
export const postMapFocus = observable({
  id: "",
  scope: "feed" as PostListScope,
  latitude: 0,
  longitude: 0,
  stamp: 0,
  /** The post itself, so its pin shows even if that map would not list it otherwise. */
  post: null as Post | null,
});

/** Show this post on its list's map, centred on its spot with its pin highlighted. */
export function showPostOnMap(post: Post, scope: PostListScope = "feed") {
  if (!post.location) return;
  postMapFocus.id = post.id;
  postMapFocus.scope = scope;
  postMapFocus.latitude = post.location.latitude;
  postMapFocus.longitude = post.location.longitude;
  postMapFocus.post = post;
  postMapFocus.stamp = Date.now();
  if (scope.startsWith("profile:")) {
    // Stay on the profile: its Posts tab switches to its own map.
    const view = profileViewsOf(scope.slice("profile:".length)).posts;
    // An own-post link (e.g. "Show my older posts") keeps the list; leave it like the map button does.
    clearOwnPostTarget();
    view.map = true;
    return;
  }
  setMapView("posts", true);
  if (location.pathname.startsWith("/dev/preview/")) return;
  const url = new URL(sectionHref("posts", { preservePanel: false }), location.href);
  if (url.pathname + url.search + url.hash !== location.pathname + location.search + location.hash)
    void goto(url, { reset: false });
}

/** Whether this list's map currently shows a tapped post. */
export function focusFor(scope: PostListScope) {
  return postMapFocus.stamp && postMapFocus.scope === scope ? postMapFocus : null;
}

export function clearPostMapFocus() {
  postMapFocus.id = "";
  postMapFocus.post = null;
  postMapFocus.stamp = 0;
}
