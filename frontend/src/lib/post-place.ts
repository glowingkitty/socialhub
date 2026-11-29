/** Tapping a post's place opens the Posts map centred there (post-place-name.ts names places). */
import { goto } from "./router";
import { observable } from "./store";
import { sectionHref } from "./navigation";
import { setMapView } from "./floating";
import type { Post } from "./types";
export { GENERIC_SPOT, nameSpot, placeText } from "./post-place-name";

/** The post whose spot the Posts map shows (set by tapping a post's place). */
export const postMapFocus = observable({ id: "", latitude: 0, longitude: 0, stamp: 0 });

/** Open the Posts map centred on this post's spot with its pin highlighted. */
export function showPostOnMap(post: Pick<Post, "id" | "location">) {
  if (!post.location) return;
  postMapFocus.id = post.id;
  postMapFocus.latitude = post.location.latitude;
  postMapFocus.longitude = post.location.longitude;
  postMapFocus.stamp = Date.now();
  setMapView("posts", true);
  const url = new URL(sectionHref("posts", { preservePanel: false }), location.href);
  if (url.pathname + url.search + url.hash !== location.pathname + location.search + location.hash)
    void goto(url, { reset: false });
}

export function clearPostMapFocus() {
  postMapFocus.id = "";
  postMapFocus.stamp = 0;
}
