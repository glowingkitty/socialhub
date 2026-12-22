/**
 * Chats side by side below the wide layout (owner request from iPad testing, 22 Dec 2026).
 *
 * From `CHAT_SPLIT_MIN_WIDTH` up to the wide layout (`WIDE_MIN_WIDTH`), an open chat in the Chats
 * section sits in the rounded pane beside a narrower 320px list column instead
 * of covering the screen: iPad portrait, half-screen windows. The width decides, never the
 * orientation. AppShell sets the `chat-split` class; AppShell.css (`--chat-split-list-width`) draws it.
 *
 * Apple: SocialHubKit LandscapeLayout.chatSplitBreakpoint, chatSplitListColumn and isChatSplit(width:).
 */
export const CHAT_SPLIT_MIN_WIDTH = 700;
/** The wide (side-by-side) layout's breakpoint (`@media (min-width: 900px)` across the CSS). */
export const WIDE_MIN_WIDTH = 900;
/** Matches while the window is in the chat split range. */
export const CHAT_SPLIT_QUERY = `(min-width: ${CHAT_SPLIT_MIN_WIDTH}px) and (max-width: ${WIDE_MIN_WIDTH - 1}px)`;

