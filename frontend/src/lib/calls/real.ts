/**
 * Calls with the real backend: installs the WebRTC engine once signed in, loads the relay
 * setting from the account's encrypted preferences, and wakes the engine when the service
 * worker relays a call push (docs/specs/calls.md).
 */
import { demo, notify } from "#lib/demo";
import { acceptCall, calls, declineCall, installCallEngine, loadRelaySetting, saveRelaySetting } from "./state";
import { createCallEngine } from "./engine";

type Core = <T = unknown>(op: string, args?: object) => Promise<T>;
let engine: ReturnType<typeof createCallEngine> | null = null;
let preferences: { get(): Promise<Record<string, unknown> | null>; set(key: string, value: unknown): Promise<void> } | null = null;
export const RELAY_PREFERENCE = "calls_always_relay";

const onWorkerMessage = (event: MessageEvent) => {
  if (event.data?.type === "socialhub-call") engine?.wake();
  const data = event.data as { type?: string; action?: string; call?: string } | null;
  if (data?.type === "socialhub-call-action" && typeof data.call === "string" && (data.action === "answer" || data.action === "decline")) {
    callAction(data.call, data.action);
  }
};

/**
 * Answer or Decline on a ringing call's notification (docs/specs/push-notifications.md): once
 * this page has the call (the engine looks now), it answers or declines it like the call screen.
 */
let pendingAction: { call: string; action: "answer" | "decline"; until: number } | null = null;
let actionTimer: ReturnType<typeof setInterval> | undefined;
function callAction(call: string, action: "answer" | "decline") {
  pendingAction = { call, action, until: Date.now() + 30_000 };
  engine?.wake();
  if (actionTimer) return;
  actionTimer = setInterval(() => {
    const pending = pendingAction;
    const current = calls.current;
    if (!pending || Date.now() > pending.until || (current?.id === pending.call && current.phase !== "incoming")) {
      pendingAction = null;
      clearInterval(actionTimer);
      actionTimer = undefined;
      return;
    }
    if (!engine || current?.id !== pending.call) return;
    pendingAction = null;
    if (pending.action === "answer") void acceptCall(current.media === "video");
    else void declineCall();
  }, 250);
}
/** Opened by a notification action while SocialHub was closed: `?call=<id>&call_action=…`. */
function actionFromUrl() {
  const url = new URL(window.location.href);
  const call = url.searchParams.get("call");
  const action = url.searchParams.get("call_action");
  if (!call || (action !== "answer" && action !== "decline")) return;
  url.searchParams.delete("call");
  url.searchParams.delete("call_action");
  window.history.replaceState(window.history.state, "", url);
  callAction(call, action);
}

export function startRealCalls(options: {
  core: Core;
  self(): string | null;
  refreshChat(chatId: string): Promise<void>;
  preferences?: typeof preferences;
}) {
  if (engine) return;
  preferences = options.preferences ?? null;
  engine = createCallEngine({
    core: options.core,
    self: options.self,
    chat(chatId) {
      const chat = demo.conversations.find((c) => c.id === chatId);
      if (!chat) return null;
      if (chat.group) return { title: chat.title, personId: chat.personIds[0], postQuantum: chat.postQuantum, group: true };
      return { title: chat.title, personId: chat.personIds[0], postQuantum: chat.postQuantum };
    },
    member(accountId) {
      // App person ids of accounts are `acct:<id>` (backend/real.ts); this account is "me".
      if (accountId === options.self()) return { personId: "me", name: "You" };
      const personId = `acct:${accountId}`;
      return { personId, name: demo.people.find((p) => p.id === personId)?.name ?? "Someone" };
    },
    refreshChat: options.refreshChat,
    notify,
  });
  installCallEngine(engine);
  loadRelaySetting();
  void preferences?.get().then((p) => loadRelaySetting(p?.[RELAY_PREFERENCE])).catch(() => {});
  navigator.serviceWorker?.addEventListener("message", onWorkerMessage);
  actionFromUrl();
}
export function stopRealCalls() {
  engine?.stop();
  engine = null;
  navigator.serviceWorker?.removeEventListener("message", onWorkerMessage);
}
/** Settings → Privacy: synced to the account's other devices (end-to-end encrypted). */
export async function setAlwaysRelay(value: boolean) {
  saveRelaySetting(value);
  await preferences?.set(RELAY_PREFERENCE, value).catch(() => {});
}
export { calls };
