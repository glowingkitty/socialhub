/**
 * Settings → Notifications and reminders → "Send test notification"
 * (docs/specs/push-notifications.md). Accounts: the server sends one push to every Apple device
 * and browser of the account (core op `push_test`) and answers each device's result, listed
 * here. Guests and the demo: this browser shows a local notification.
 * The Apple app mirrors the wording in `PushTest.swift` (SocialHubKit).
 */
import { t, type MessageKey, type MessageParams } from "#lib/i18n";
import { backend } from "./backend";
import { observable } from "./store";
import { askPermission, currentEndpoint, ensurePush, pushState } from "./web-push";

/** One device in the server's answer. */
export interface PushTestWireDevice {
  channel: "apns" | "web";
  platform: string;
  environment: string | null;
  this_device: boolean;
  ok: boolean;
  status: number | null;
  reason: string | null;
  removed: boolean;
  failures?: number;
  last_success_at?: string | null;
}
export interface PushTestWire {
  apns_configured: boolean;
  devices: PushTestWireDevice[];
}

/** One line of the result list. */
export interface PushTestLine {
  label: string;
  status: string;
  ok: boolean;
}
export type PushTestView =
  | { state: "idle" }
  | { state: "sending" }
  | { state: "done"; lines: PushTestLine[]; note?: string }
  | { state: "error"; message: string };

/** The settings row's state (the last test and its result). */
export const pushTest = observable({ view: { state: "idle" } as PushTestView });

/** Keys of messages without placeholders. */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];
const DEVICE: Record<string, PlainKey> = { ios: "notifications.deviceIos", macos: "notifications.deviceMac", web: "notifications.deviceWeb" };

/** The device's name in the list ("This browser" for the device that asked). */
export function deviceLabel(device: Pick<PushTestWireDevice, "platform" | "this_device">, here = t("notifications.thisBrowser")): string {
  if (device.this_device) return here;
  return DEVICE[device.platform] ? t(DEVICE[device.platform]) : device.platform;
}

/** What happened to one device's push, in words. */
export function deviceStatus(device: PushTestWireDevice): string {
  if (device.ok) return t("notifications.testSent");
  if (device.reason === "server_not_configured") return t("notifications.testNotConfigured");
  if (device.removed) return t("notifications.testRemoved");
  const reason = device.reason ?? (device.status ? t("notifications.testErrorStatus", { status: String(device.status) }) : t("notifications.testNoAnswer"));
  const failures = device.failures ?? 0;
  return failures > 1 ? t("notifications.testNotSentStreak", { reason, count: failures }) : t("notifications.testNotSent", { reason });
}

/** The list shown under the button; an empty answer explains how to register a device. */
export function describe(result: PushTestWire, here = t("notifications.thisBrowser")): { lines: PushTestLine[]; note?: string } {
  const lines = result.devices.map((device) => ({ label: deviceLabel(device, here), status: deviceStatus(device), ok: device.ok }));
  if (!lines.length) return { lines, note: t("notifications.testNoDevices") };
  if (!result.apns_configured && result.devices.some((device) => device.channel === "apns")) {
    return { lines, note: t("notifications.testApnsUnreachable") };
  }
  return { lines };
}

/** Sends the test from this browser and returns what to show. */
export async function sendTestNotification(): Promise<PushTestView> {
  const api = backend().reminders;
  const granted = await askPermission();
  if (!api?.available()) {
    // Guests and the demo: no server push; this browser shows one notification itself.
    if (!granted) return { state: "error", message: t("notifications.testBlockedBrowser") };
    try {
      new Notification(t("notifications.testTitle"), { body: t("notifications.testBodyBrowser"), tag: "socialhub-test" });
    } catch {
      return { state: "error", message: t("notifications.testCantShow") };
    }
    return { state: "done", lines: [{ label: t("notifications.thisBrowser"), status: t("notifications.testShownLocal"), ok: true }] };
  }
  if (granted && !pushState.subscribed) await ensurePush(api);
  try {
    const result = await api.pushTest(await currentEndpoint());
    const view = describe(result);
    const blocked = granted ? undefined : t("notifications.testBlockedNote");
    return { state: "done", lines: view.lines, note: [view.note, blocked].filter(Boolean).join(" ") || undefined };
  } catch (error) {
    return { state: "error", message: error instanceof Error && /limited|429/.test(error.message) ? t("notifications.testTooMany") : t("notifications.testSendFailed") };
  }
}
