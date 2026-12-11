/**
 * The offline banner's wording (docs/specs/offline.md; Apple kit FeedCache.swift `OfflineNotice`).
 * One place (`shell.offline*` keys). Pure: no browser APIs (unit tested).
 */
import { t } from "#lib/i18n";
import { formatDate, locale } from "#lib/i18n/format";

/** "You’re offline · this may be out of date" in the UI language. */
export function offlineFeed() {
  return t("shell.offlineFeed");
}
/**
 * English only, kept until its users (PostsPage, EventsPage, SpacesPage) call `offlineFeed()`
 * at render.
 */
export const OFFLINE_FEED = "You’re offline · this may be out of date"; // i18n-ignore: deprecated English constant, see offlineFeed()

/** "You're offline · showing messages as of 02:31" (another day: "as of 7 Dec, 02:31"). */
export function offlineChatNotice(asOf: number | undefined, now = Date.now(), timeZone?: string): string {
  if (asOf === undefined) return t("shell.offlineChatSaved");
  const day = (at: number) => new Intl.DateTimeFormat("en-GB", { year: "numeric", month: "numeric", day: "numeric", timeZone }).format(at); // i18n-ignore: day comparison only
  const sameDay = day(asOf) === day(now);
  let time: string;
  if (locale().startsWith("en")) {
    // English keeps "02:31" / "7 Dec, 02:31".
    const clock = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone }).format(asOf); // i18n-ignore
    time = sameDay ? clock : `${new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", timeZone }).format(asOf)}, ${clock}`; // i18n-ignore
  } else {
    time = formatDate(asOf, sameDay ? { hour: "2-digit", minute: "2-digit", timeZone } : { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", timeZone });
  }
  return t("shell.offlineChatAsOf", { time });
}
