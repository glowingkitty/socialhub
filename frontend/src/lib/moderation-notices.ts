/**
 * In-app notices for your hidden posts and comments (a report confirmed they break the
 * guidelines; docs/specs/posting.md "Strikes", owner decision 30 Nov 2026). Each unseen notice
 * shows one banner that opens the post pinned on your own profile (or Settings → Moderation
 * status for a comment). The server also emails and pushes; the push carries ids only and the
 * service worker tells a visible page to look here (`socialhub-moderation`). Never who reported.
 */
import { t } from "#lib/i18n";
import { backend } from "./backend";
import { pushBanner } from "./notifications";
import { goto } from "./router";
import type { ModerationNotice } from "./backend/types";

let started = false;
/** Notices this page already announced (shown once per visit; marked seen when opened). */
const announced = new Set<string>();

function announce(notice: ModerationNotice) {
  if (notice.seen || announced.has(notice.id)) return;
  announced.add(notice.id);
  pushBanner({
    id: `moderation-${notice.id}`,
    kind: "moderation",
    title: t(notice.kind === "account_frozen" ? "notifications.moderationFrozen" : notice.kind === "comment_hidden" ? "notifications.moderationCommentHidden" : notice.kind === "message_strike" ? "notifications.moderationMessage" : "notifications.moderationPostHidden"),
    body: t(notice.kind === "account_frozen" ? "notifications.moderationFrozenBody" : "notifications.moderationBody"),
    onOpen: () => { void backend().posts.noticesSeen?.([notice.id]).catch(() => {}); },
    href: notice.link,
  });
}

/** Look for unseen notices now. Returns whether an account answered (null: not signed in yet). */
export async function checkModerationNotices() {
  const standing = await backend().posts.moderation?.().catch(() => null);
  if (!standing) return false;
  for (const notice of standing.notices ?? []) announce(notice);
  return true;
}

export function startModerationNotices() {
  if (started || typeof window === "undefined") return;
  started = true;
  // Until an account is signed in (the session loads after the shell), try every few seconds.
  let tries = 0;
  const first = async () => {
    if (await checkModerationNotices() || ++tries > 20) return;
    window.setTimeout(() => void first(), 3000);
  };
  window.setTimeout(() => void first(), 500);
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "visible") void checkModerationNotices();
  });
  navigator.serviceWorker?.addEventListener("message", (event) => {
    const message = event.data as { type?: string; href?: string } | null;
    if (message?.type === "socialhub-moderation") void checkModerationNotices();
    // A clicked moderation notification while SocialHub was open: go there.
    if (message?.type === "socialhub-open-href" && typeof message.href === "string" && message.href.startsWith("/")) void goto(message.href);
  });
}
