/**
 * The in-context notification ask (docs/specs/notification-permission.md) at runtime: a moment
 * (a message sent or received in a chat, a post published, an event created) may show one card;
 * its primary asks the browser (then subscribes this browser for an account) or opens
 * Settings → Notifications and reminders. Never called on page load. Decisions: lib/notification-ask.ts.
 */
import { observable } from "./store";
import { t, type MessageKey, type MessageParams } from "#lib/i18n";
import {
  askPermissionState,
  banner,
  decide,
  loadAskState,
  saveAskState,
  type AskCardKind,
  type AskMoment,
  type AskPrimary,
  type AskState,
} from "./notification-ask";
import { allowNotifications } from "./chat-reminders";
import { refreshPermission } from "./web-push";

/** Keys of messages without placeholders. */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

const ASK_TITLES: Record<Exclude<AskMoment, "message">, PlainKey> = {
  post: "notifications.askTitlePost",
  event: "notifications.askTitleEvent",
};
const ASK_BODIES: Record<AskMoment, PlainKey> = {
  message: "notifications.askBodyMessage",
  post: "notifications.askBodyPost",
  event: "notifications.askBodyEvent",
};

/** The card's title (same wording as the Apple app's `NotificationAsk.title`). */
export function askTitle(moment: AskMoment, chatTitle?: string) {
  if (moment !== "message") return t(ASK_TITLES[moment]);
  const name = chatTitle?.trim();
  return name ? t("notifications.askTitleMessage", { name }) : t("notifications.askTitleMessageSomeone");
}
export const askBody = (moment: AskMoment, card: AskCardKind) => t(card === "explain" ? ASK_BODIES[moment] : "notifications.askBodyRemind");
export const primaryLabel = (primary: AskPrimary) => t(primary === "settings" ? "notifications.askPrimarySettings" : "notifications.askPrimaryPrompt");
export const bannerText = () => t("notifications.askBannerText");

const PROMPT_TIME_KEY = "socialhub.notificationAsk.lastShown";
export function latestNotificationPrompt(): number {
  try {
    return Number(localStorage.getItem(PROMPT_TIME_KEY)) || 0;
  } catch {
    return 0;
  }
}

export interface AskCard {
  kind: AskCardKind;
  moment: AskMoment;
  title: string;
  body: string;
  primary: AskPrimary;
  primaryLabel: string;
}

export const notificationAsk = observable({
  card: null as AskCard | null,
  state: loadAskState() as AskState,
  /** Counts "Turn on in Settings" taps; AppShell opens Settings → Notifications and reminders. */
  settingsRequest: 0,
});

/**
 * Test builds (`VITE_SOCIALHUB_TEST`): the cards stay away unless a spec or proof turns them on
 * (`localStorage["socialhub-test-notification-ask"] = "1"`), so they don't cover the controls
 * other flow specs press (tests/flows/notification-ask.spec.ts covers them).
 */
const testOff = () => {
  if (!import.meta.env?.VITE_SOCIALHUB_TEST) return false;
  try {
    return localStorage.getItem("socialhub-test-notification-ask") !== "1";
  } catch {
    return true;
  }
};

/** A moment happened: show its card when the decision says so. */
export function askAt(moment: AskMoment, chatTitle?: string) {
  const permission = askPermissionState();
  if (!permission || notificationAsk.card || testOff()) return;
  const decision = decide(moment, permission, notificationAsk.state);
  if (!decision.card || !decision.primary) return;
  notificationAsk.state = decision.state;
  saveAskState(decision.state);
  try {
    localStorage.setItem(PROMPT_TIME_KEY, String(Date.now()));
  } catch {
    // The visible card still takes priority when storage is unavailable.
  }
  notificationAsk.card = {
    kind: decision.card,
    moment,
    title: askTitle(moment, chatTitle),
    body: askBody(moment, decision.card),
    primary: decision.primary,
    primaryLabel: primaryLabel(decision.primary),
  };
}

async function turnOn(primary: AskPrimary) {
  if (primary === "settings") {
    notificationAsk.settingsRequest += 1;
    return;
  }
  await allowNotifications().catch(() => {});
  refreshPermission();
}

/** The card's primary ("Turn on notifications" / "Turn on in Settings"). */
export function answerCard() {
  const card = notificationAsk.card;
  notificationAsk.card = null;
  if (card) void turnOn(card.primary);
}

/** "Not now", Escape or closing the card. */
export function dismissCard() {
  notificationAsk.card = null;
}

/** Chats banner: shown while asked, not granted and not closed. */
export function showsAskBanner() {
  const permission = askPermissionState();
  // Not beside the card it follows from (the state counts as asked once the card shows).
  return !!permission && !notificationAsk.card && banner(permission, notificationAsk.state);
}

/** The banner's "Turn on": the same action as the reminder card's primary. */
export function bannerTurnOn() {
  void turnOn(askPermissionState() === "denied" ? "settings" : "prompt");
}

export function closeAskBanner() {
  notificationAsk.state = { ...notificationAsk.state, bannerClosed: true };
  saveAskState(notificationAsk.state);
}
