import { useSyncExternalStore } from "react";
import { DEMO_TODAY, postDate } from "./list-groups";
import type { Post } from "./types";

export function postCreatedAt(post: Post): number | undefined {
  if (post.createdAt) {
    const time = Date.parse(post.createdAt);
    if (Number.isFinite(time)) return time;
  }
  // Older fixtures use display strings relative to the original demo day.
  const date = postDate(post.time, DEMO_TODAY);
  if (date) return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate(), date.getHours(), date.getMinutes());
}

export function formatPostTime(created: number, now: number, compact = false, locale?: string) {
  const age = Math.max(0, now - created);
  const date = new Date(created);
  const today = new Date(now);
  const relative = new Intl.RelativeTimeFormat(locale, { numeric: "auto" });
  const language = relative.resolvedOptions().locale;
  if (age < 60_000) return language.startsWith("en") ? "just now" : relative.format(0, "second");
  if (age < 3_600_000) {
    const label = new Intl.RelativeTimeFormat(locale, { style: "short" }).format(-Math.floor(age / 60_000), "minute");
    return language.startsWith("en") ? label.replace("min.", "min") : label;
  }
  const calendarDay = (value: Date) => Date.UTC(value.getFullYear(), value.getMonth(), value.getDate());
  const days = Math.round((calendarDay(today) - calendarDay(date)) / 86_400_000);
  if (days === 0 && age < 4 * 3_600_000) {
    const hours = Math.floor(age / 3_600_000);
    return compact
      ? new Intl.NumberFormat(locale, { style: "unit", unit: "hour", unitDisplay: "short" }).format(hours).replace(/ hr$/, " h")
      : relative.format(-hours, "hour");
  }
  if (days === 0 || days === 1) {
    const label = relative.format(-days, "day");
    return compact ? label : label + ", " + new Intl.DateTimeFormat(locale, { timeStyle: "short" }).format(date);
  }
  return new Intl.DateTimeFormat(locale, {
    month: "short", day: "numeric", ...(today.getFullYear() !== date.getFullYear() && { year: "numeric" }),
  }).format(date);
}

const listeners = new Set<() => void>();
let now = Date.now();
let timer: number;
function tick() {
  now = Date.now();
  for (const listener of listeners) listener();
}
function subscribe(listener: () => void) {
  if (!listeners.size) {
    now = Date.now();
    timer = window.setInterval(tick, 60_000);
    window.addEventListener("pageshow", tick);
    window.addEventListener("focus", tick);
    document.addEventListener("visibilitychange", tick);
  }
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
    if (listeners.size) return;
    window.clearInterval(timer);
    window.removeEventListener("pageshow", tick);
    window.removeEventListener("focus", tick);
    document.removeEventListener("visibilitychange", tick);
  };
}

export function usePostClock() {
  return useSyncExternalStore(subscribe, () => now);
}
