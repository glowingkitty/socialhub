/**
 * Calls with the real backend: installs the WebRTC engine once signed in, loads the relay
 * setting from the account's encrypted preferences, and wakes the engine when the service
 * worker relays a call push (docs/specs/calls.md).
 */
import { demo, notify } from "#lib/demo";
import { calls, installCallEngine, loadRelaySetting, saveRelaySetting } from "./state";
import { createCallEngine } from "./engine";

type Core = <T = unknown>(op: string, args?: object) => Promise<T>;
let engine: ReturnType<typeof createCallEngine> | null = null;
let preferences: { get(): Promise<Record<string, unknown> | null>; set(key: string, value: unknown): Promise<void> } | null = null;
export const RELAY_PREFERENCE = "calls_always_relay";

const onWorkerMessage = (event: MessageEvent) => {
  if (event.data?.type === "socialhub-call") engine?.wake();
};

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
      return chat && !chat.group ? { title: chat.title, personId: chat.personIds[0], postQuantum: chat.postQuantum } : null;
    },
    refreshChat: options.refreshChat,
    notify,
  });
  installCallEngine(engine);
  loadRelaySetting();
  void preferences?.get().then((p) => loadRelaySetting(p?.[RELAY_PREFERENCE])).catch(() => {});
  navigator.serviceWorker?.addEventListener("message", onWorkerMessage);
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
