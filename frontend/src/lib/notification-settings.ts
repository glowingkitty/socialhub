/**
 * Content notifications (docs/specs/push-notifications.md "Content notifications"): the five
 * switches in Settings → Notifications and reminders, and chat mutes that every device and the
 * push sender agree on. Accounts keep both on the server (core ops `notification_settings`,
 * `notification_settings_set`, `chat_mute`); guests and the demo keep them in this browser.
 * The Apple app mirrors this in `NotificationSettings.swift` (SocialHubKit).
 */
import { t, type MessageKey, type MessageParams } from "#lib/i18n";
import { backend } from "./backend";
import type { NotificationSwitches } from "./backend/types";
import { saveDemo } from "./demo";
import { observable } from "./store";
import type { Conversation } from "./types";

export type { NotificationSwitches };
export type NotificationSwitch = keyof NotificationSwitches;
/** Keys of messages without placeholders. */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];
export const NOTIFICATION_SWITCHES: { id: NotificationSwitch; labelKey: PlainKey }[] = [
  { id: "messages", labelKey: "notifications.typeMessages" },
  { id: "groups", labelKey: "notifications.typeGroups" },
  { id: "calls", labelKey: "notifications.typeCalls" },
  { id: "likes", labelKey: "notifications.typeLikes" },
  { id: "comments", labelKey: "notifications.typeComments" },
];
export const DEFAULT_SWITCHES: NotificationSwitches = { messages: true, groups: true, calls: true, likes: true, comments: true };
const LOCAL_KEY = "socialhub-notification-switches-v1";

export const notificationSwitches = observable({
  value: { ...DEFAULT_SWITCHES } as NotificationSwitches,
  /** A save failed: the switches show what the server has. */
  error: null as string | null,
});

const accountApi = () => {
  const api = backend().reminders;
  return api?.available() && api.notificationSettings && api.setNotificationSettings ? api : null;
};

/** Every switch a boolean; anything missing or malformed is on (the default). */
export function readSwitches(value: unknown): NotificationSwitches {
  const row = value && typeof value === "object" ? (value as Record<string, unknown>) : {};
  return Object.fromEntries(NOTIFICATION_SWITCHES.map(({ id }) => [id, row[id] !== false])) as unknown as NotificationSwitches;
}

function loadLocal() {
  try {
    const stored = localStorage.getItem(LOCAL_KEY);
    if (stored) notificationSwitches.value = readSwitches(JSON.parse(stored));
  } catch {
    /* Defaults. */
  }
}
if (typeof window !== "undefined") loadLocal();

/** Signed in: the account's switches from the server (else this browser's). */
export async function loadNotificationSwitches() {
  const api = accountApi();
  if (!api) return loadLocal();
  try {
    notificationSwitches.value = readSwitches(await api.notificationSettings!());
    notificationSwitches.error = null;
  } catch {
    /* Keep what is shown; the next load tries again. */
  }
}

/** One switch, at once on screen; an account saves all five on the server. */
export async function setNotificationSwitch(id: NotificationSwitch, on: boolean) {
  const before = notificationSwitches.value;
  const next = { ...before, [id]: on };
  notificationSwitches.value = next;
  notificationSwitches.error = null;
  const api = accountApi();
  if (!api) {
    try {
      localStorage.setItem(LOCAL_KEY, JSON.stringify(next));
    } catch {
      /* Kept for this page only. */
    }
    return;
  }
  try {
    const saved = await api.setNotificationSettings!(next);
    if (saved && typeof saved === "object") notificationSwitches.value = readSwitches(saved);
  } catch {
    notificationSwitches.value = before;
    notificationSwitches.error = t("notifications.typesSaveFailed");
  }
}

/**
 * Mute (ISO time or "always") or unmute (null) a chat: at once here, and for an account on the
 * server so other devices and pushes follow. A failed save puts the earlier mute back.
 */
export async function setChatMute(chat: Conversation, until: string | null) {
  const before = chat.mutedUntil ?? null;
  chat.mutedUntil = until;
  saveDemo();
  const mute = backend().chats?.mute;
  if (!mute) return;
  try {
    await mute(chat.id, until);
  } catch (error) {
    chat.mutedUntil = before;
    saveDemo();
    throw error;
  }
}
