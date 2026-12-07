/**
 * Asking for notification permission in context (docs/specs/notification-permission.md): which
 * card a moment gets (explanation, reminder or none) and whether the Chats banner shows. Pure,
 * tested with the vectors the Apple kit shares (tests/unit/notification-ask.vectors.json).
 * The Apple app mirrors this in `NotificationAsk.swift`. The cards and their actions:
 * lib/notification-ask-flow.ts.
 */

export type AskMoment = "message" | "post" | "event";
export type AskPermission = "granted" | "default" | "denied";
export type AskCardKind = "explain" | "remind";
export type AskPrimary = "prompt" | "settings";

/** Per device, never synced (localStorage `socialhub.notificationAsk.v1`). */
export interface AskState {
  /** The explanation card was shown and answered (any button, or closed). */
  asked: boolean;
  /** Moment kinds that already had their card (the explanation card's moment counts too). */
  reminded: AskMoment[];
  bannerClosed: boolean;
}

export interface AskDecision {
  card: AskCardKind | null;
  primary: AskPrimary | null;
  /** The state once the card was shown (answering doesn't change it further). */
  state: AskState;
}

export const ASK_KEY = "socialhub.notificationAsk.v1";
export const emptyAskState = (): AskState => ({ asked: false, reminded: [], bannerClosed: false });

const withMoment = (reminded: AskMoment[], moment: AskMoment) => [...new Set([...reminded, moment])].sort();

export function decide(moment: AskMoment, permission: AskPermission, state: AskState): AskDecision {
  const primary: AskPrimary = permission === "denied" ? "settings" : "prompt";
  if (permission === "granted") return { card: null, primary: null, state };
  if (!state.asked) return { card: "explain", primary, state: { ...state, asked: true, reminded: withMoment(state.reminded, moment) } };
  if (state.reminded.includes(moment)) return { card: null, primary: null, state };
  return { card: "remind", primary, state: { ...state, reminded: withMoment(state.reminded, moment) } };
}

export function banner(permission: AskPermission, state: AskState): boolean {
  return state.asked && permission !== "granted" && !state.bannerClosed;
}

const MOMENTS: AskMoment[] = ["message", "post", "event"];

/** The saved state; anything missing or malformed reads as the empty state (an upgrade). */
export function loadAskState(): AskState {
  try {
    const raw = typeof localStorage === "undefined" ? null : localStorage.getItem(ASK_KEY);
    if (!raw) return emptyAskState();
    const value = JSON.parse(raw) as Partial<AskState>;
    return {
      asked: value.asked === true,
      reminded: Array.isArray(value.reminded) ? value.reminded.filter((m): m is AskMoment => MOMENTS.includes(m)) : [],
      bannerClosed: value.bannerClosed === true,
    };
  } catch {
    return emptyAskState();
  }
}

export function saveAskState(state: AskState) {
  try {
    localStorage.setItem(ASK_KEY, JSON.stringify(state));
  } catch {
    /* Private mode or full storage: the card may show again next time. */
  }
}

/** The browser's answer; null without a Notification API (then no card and no banner). */
export function askPermissionState(): AskPermission | null {
  if (typeof Notification === "undefined") return null;
  const value = Notification.permission;
  return value === "granted" || value === "denied" ? value : "default";
}

export const ASK_TITLES: Record<AskMoment, (chatTitle?: string) => string> = {
  message: (chatTitle) => `Get notified when ${chatTitle?.trim() || "someone"} replies`,
  post: () => "Get notified when someone comments",
  event: () => "Get notified when someone joins",
};

export const ASK_BODIES: Record<AskMoment, string> = {
  message: "SocialHub tells you about new messages and calls, even when the app is closed. Previews stay end-to-end encrypted.",
  post: "Hear about comments and likes on your posts, even when the app is closed.",
  event: "Hear when people join your event or reply, even when the app is closed.",
};

export const REMIND_BODY = "Notifications are off for SocialHub.";
export const BANNER_TEXT = "Notifications are off. You won’t hear about new messages.";
export const primaryLabel = (primary: AskPrimary) => (primary === "settings" ? "Turn on in Settings" : "Turn on notifications");
