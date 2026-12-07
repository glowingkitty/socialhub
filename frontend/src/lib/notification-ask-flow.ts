/**
 * The in-context notification ask (docs/specs/notification-permission.md) at runtime: a moment
 * (a message sent or received in a chat, a post published, an event created) may show one card;
 * its primary asks the browser (then subscribes this browser for an account) or opens
 * Settings → Notifications and reminders. Never called on page load. Decisions: lib/notification-ask.ts.
 */
import { observable } from "./store";
import {
  ASK_BODIES,
  ASK_TITLES,
  REMIND_BODY,
  askPermissionState,
  banner,
  decide,
  loadAskState,
  primaryLabel,
  saveAskState,
  type AskCardKind,
  type AskMoment,
  type AskPrimary,
  type AskState,
} from "./notification-ask";
import { allowNotifications } from "./chat-reminders";
import { refreshPermission } from "./web-push";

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
  notificationAsk.card = {
    kind: decision.card,
    moment,
    title: ASK_TITLES[moment](chatTitle),
    body: decision.card === "explain" ? ASK_BODIES[moment] : REMIND_BODY,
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
