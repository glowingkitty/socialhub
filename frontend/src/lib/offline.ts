/**
 * Whether this browser is offline (`navigator.onLine` and its events), for the offline banner and
 * the refresh when the network comes back (docs/specs/offline.md; Apple App/AppModel+Offline.swift
 * `Connectivity`). Thin browser API only: what renders offline comes from the encrypted core
 * journal (chats) and the sealed feed (backend/feed-cache.ts).
 */
import { observable } from "./store";

export { OFFLINE_FEED, offlineFeed, offlineChatNotice } from "./offline-copy";

export const connectivity = observable({
  offline: typeof navigator !== "undefined" && navigator.onLine === false,
});

/** When each chat's history last came from the server (the chat banner's "as of"). */
export const chatReadAt = new Map<string, number>();

const reconnect = new Set<() => void>();
/** Called once each time the network comes back. Returns the unsubscribe. */
export function onReconnect(callback: () => void): () => void {
  reconnect.add(callback);
  return () => void reconnect.delete(callback);
}

if (typeof window !== "undefined") {
  window.addEventListener("offline", () => {
    connectivity.offline = true;
  });
  window.addEventListener("online", () => {
    connectivity.offline = false;
    for (const callback of reconnect) callback();
  });
}
