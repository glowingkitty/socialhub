import { t } from "#lib/i18n";
import { formatDate, formatTime } from "#lib/i18n/format";

/**
 * After scheduling a post (owner, build 14): "Scheduled for today at 19:30", tomorrow, or the date
 * (Apple `ComposerCopy.scheduledFor`).
 */
export function scheduledFor(when: Date | string, now = new Date()): string {
  const date = typeof when === "string" ? new Date(when) : when;
  const time = formatTime(date, { hour: "2-digit", minute: "2-digit" });
  const day = (value: Date) => `${value.getFullYear()}-${value.getMonth()}-${value.getDate()}`;
  if (day(date) === day(now)) return t("composer.scheduledToday", { time });
  const tomorrow = new Date(now);
  tomorrow.setDate(now.getDate() + 1);
  if (day(date) === day(tomorrow)) return t("composer.scheduledTomorrow", { time });
  const options: Intl.DateTimeFormatOptions = { weekday: "short", day: "numeric", month: "short" };
  if (date.getFullYear() !== now.getFullYear()) options.year = "numeric";
  return t("composer.scheduledOn", { date: formatDate(date, options), time });
}
