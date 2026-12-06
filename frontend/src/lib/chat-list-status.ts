/**
 * Where the chat list on screen comes from (docs/specs/chat-list.md). "No chats" may only show
 * once a sync confirmed it: until then the list shows the cached chats, or skeleton rows when
 * there is no cache yet. The fixture demo has nothing to sync and starts synced.
 */
import { observable } from "./store";

export const chatListStatus = observable({
  /** A chat list from the server was applied in this page load. */
  synced: true,
  /** The rows on screen came from this device's encrypted cache (before the first sync). */
  fromCache: false,
  /** Milliseconds from page start to the first rows on screen, and to the first sync. */
  cacheMs: null as number | null,
  syncMs: null as number | null,
});

/** Skeleton rows instead of an empty list: nothing to show yet and nothing confirmed. */
export const chatListLoading = (count: number) => !chatListStatus.synced && count === 0;
