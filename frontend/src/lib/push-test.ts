/**
 * Settings → Notifications and reminders → "Send test notification"
 * (docs/specs/push-notifications.md). Accounts: the server sends one push to every Apple device
 * and browser of the account (core op `push_test`) and answers each device's result, listed
 * here. Guests and the demo: this browser shows a local notification.
 * The Apple app mirrors the wording in `PushTest.swift` (SocialHubKit).
 */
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

const DEVICE: Record<string, string> = { ios: "iPhone or iPad", macos: "Mac", web: "Browser" };

/** The device's name in the list ("This browser" for the device that asked). */
export function deviceLabel(device: Pick<PushTestWireDevice, "platform" | "this_device">, here = "This browser"): string {
  if (device.this_device) return here;
  return DEVICE[device.platform] ?? device.platform;
}

/** What happened to one device's push, in words. */
export function deviceStatus(device: PushTestWireDevice): string {
  if (device.ok) return "Sent. It should appear in a few seconds.";
  if (device.reason === "server_not_configured") return "Not sent: Apple notifications aren’t set up on the server yet.";
  if (device.removed) return "Not sent: this device’s registration was out of date and was removed. Open SocialHub on it to register again.";
  const why = device.reason ?? (device.status ? `error ${device.status}` : "no answer");
  const streak = (device.failures ?? 0) > 1 ? ` (failed ${device.failures} times in a row)` : "";
  return `Not sent: ${why}${streak}.`;
}

/** The list shown under the button; an empty answer explains how to register a device. */
export function describe(result: PushTestWire, here = "This browser"): { lines: PushTestLine[]; note?: string } {
  const lines = result.devices.map((device) => ({ label: deviceLabel(device, here), status: deviceStatus(device), ok: device.ok }));
  if (!lines.length) return { lines, note: "No device gets notifications for this account yet. Allow notifications on a device first." };
  if (!result.apns_configured && result.devices.some((device) => device.channel === "apns")) {
    return { lines, note: "Apple devices are registered, but the server can’t reach them yet." };
  }
  return { lines };
}

/** Sends the test from this browser and returns what to show. */
export async function sendTestNotification(): Promise<PushTestView> {
  const api = backend().reminders;
  const granted = await askPermission();
  if (!api?.available()) {
    // Guests and the demo: no server push; this browser shows one notification itself.
    if (!granted) return { state: "error", message: "Notifications are blocked for SocialHub in this browser. Allow them in the browser’s site settings." };
    try {
      new Notification("Test notification", { body: "Notifications work in this browser.", tag: "socialhub-test" });
    } catch {
      return { state: "error", message: "This browser can’t show notifications here." };
    }
    return { state: "done", lines: [{ label: "This browser", status: "Shown here (without an account nothing is sent from the server).", ok: true }] };
  }
  if (granted && !pushState.subscribed) await ensurePush(api);
  try {
    const result = await api.pushTest(await currentEndpoint());
    const view = describe(result);
    const blocked = granted ? undefined : "Notifications are blocked in this browser, so it gets none.";
    return { state: "done", lines: view.lines, note: [view.note, blocked].filter(Boolean).join(" ") || undefined };
  } catch (error) {
    return { state: "error", message: error instanceof Error && /limited|429/.test(error.message) ? "Too many tests. Try again in a minute." : "Couldn’t send the test notification." };
  }
}
