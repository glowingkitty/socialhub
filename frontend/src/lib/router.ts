import { shortPostId } from "./post-share-route";
import { profileSharePath } from "./profile-share-route";
import { useSyncExternalStore } from "react";
const navigationEvent = "socialhub:navigate";
function subscribe(callback: () => void) {
  for (const event of ["popstate", "hashchange", navigationEvent])
    window.addEventListener(event, callback);
  return () => {
    for (const event of ["popstate", "hashchange", navigationEvent])
      window.removeEventListener(event, callback);
  };
}
export function usePage() {
  const href = useSyncExternalStore(
    subscribe,
    () => window.location.href,
    () => "http://localhost/",
  );
  const url = new URL(href);
  return {
    url,
    shallow: { url },
    params: {
      path: decodeURIComponent(url.pathname.replace(/^\/dev\/preview\/?/, "")),
    },
  };
}
export async function goto(
  target: string | URL,
  options: {
    replace?: boolean;
    shallow?: boolean;
    reset?: boolean;
    state?: object;
  } = {},
) {
  const url = new URL(String(target), window.location.href),
    previous = window.location.pathname;
  if (url.origin !== window.location.origin) {
    window.location.assign(url.href);
    return;
  }
  if (url.href !== window.location.href) {
    window.history[options.replace ? "replaceState" : "pushState"](
      options.state ?? {},
      "",
      url,
    );
    window.dispatchEvent(new Event(navigationEvent));
    if (
      options.reset !== false &&
      !options.shallow &&
      url.pathname !== previous
    )
      window.scrollTo(0, 0);
  }
}
export function installNavigation() {
  const click = (event: MouseEvent) => {
    if (
      event.defaultPrevented ||
      event.button !== 0 ||
      event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.altKey
    )
      return;
    const anchor = (event.target as Element).closest?.("a");
    if (!anchor || anchor.target || anchor.hasAttribute("download")) return;
    const url = new URL(anchor.href);
    if (
      url.origin !== location.origin ||
      (!shortPostId(url.pathname) && !profileSharePath(url.pathname) && !/^\/(?:$|people$|posts$|events$|spaces$|chats$|profile$|profile\/own\/posts\/[^/]+\/?$|add_contact$|learn-more\/?$|dev\/)/.test(
        url.pathname,
      ))
    )
      return;
    event.preventDefault();
    void goto(url, { reset: false });
  };
  document.addEventListener("click", click);
  return () => document.removeEventListener("click", click);
}
