/**
 * The offline banner's wording (docs/specs/offline.md; Apple kit FeedCache.swift `OfflineNotice`).
 * One place, ready for translation. Pure: no browser APIs (unit tested).
 */
export const OFFLINE_FEED = "You’re offline · this may be out of date";
export const OFFLINE_CHAT_SAVED = "You’re offline · showing saved messages";

/** "You're offline · showing messages as of 02:31" (another day: "as of 7 Dec, 02:31"). */
export function offlineChatNotice(asOf: number | undefined, now = Date.now(), timeZone?: string): string {
  if (asOf === undefined) return OFFLINE_CHAT_SAVED;
  const time = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone }).format(asOf);
  const day = (at: number) => new Intl.DateTimeFormat("en-GB", { year: "numeric", month: "numeric", day: "numeric", timeZone }).format(at);
  const date = day(asOf) === day(now) ? "" : `${new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", timeZone }).format(asOf)}, `;
  return `You’re offline · showing messages as of ${date}${time}`;
}
