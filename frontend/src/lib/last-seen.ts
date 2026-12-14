/**
 * Rough last seen (docs/specs/last-seen.md): "Active today", "Active this week" or "Active over a
 * week ago" under the name of someone met in person, in the one-to-one chat header and on their
 * profile. Never an exact time, never in groups. Live accounts: the Rust core decides who and
 * what (`last_seen`, `last_seen_set`, `last_seen_activity`); the demo uses the fixtures' values.
 * Native: LastSeen.swift (kit) and LastSeenSettingsView.swift.
 */
import { observable } from "./store";
import { t } from "#lib/i18n";
import type { Person } from "./types";

export type LastSeen = "today" | "week" | "older";

const KEY = "socialhub-last-seen-v1";

/** This account's switch ("Show when I was last active"): on by default, mutual. */
export const lastSeenState = observable<{ enabled: boolean }>({ enabled: readSaved() });

function readSaved(): boolean {
  try {
    return typeof localStorage === "undefined" || localStorage.getItem(KEY) !== "off";
  } catch {
    return true;
  }
}

/** The demo's switch (the live switch is the account's synced setting in the core). */
export function setDemoLastSeen(on: boolean) {
  lastSeenState.enabled = on;
  try {
    if (on) localStorage.removeItem(KEY);
    else localStorage.setItem(KEY, "off");
  } catch {
    /* The in-memory choice still applies. */
  }
}

/** Minutes east of UTC: the core counts days on this device's calendar. */
export const timezoneOffset = () => -new Date().getTimezoneOffset();

export const isLastSeen = (value: unknown): value is LastSeen => value === "today" || value === "week" || value === "older";

/** The line to show for a person, or null (switch off, not met in person, nothing known). */
export function lastSeenLine(person: Pick<Person, "lastSeen" | "connected" | "meetingKind" | "dummy"> | undefined): string | null {
  if (!person || !lastSeenState.enabled || !person.connected || person.meetingKind === "online" || person.dummy) return null;
  switch (person.lastSeen) {
    case "today": return t("people.lastSeenToday");
    case "week": return t("people.lastSeenWeek");
    case "older": return t("people.lastSeenOlder");
    default: return null;
  }
}
