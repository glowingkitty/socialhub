/**
 * This device was paused: the account goes on on another one (Guest and Plus). Nothing here is cleared.
 * Remembered, so a restart shows the page at once and never an app that seems to have lost things.
 */
import { observable } from "./store";

const KEY = "socialhub.device-paused";
const remembered = () => { try { return localStorage.getItem(KEY) === "1"; } catch { return false; } };

export const devicePause = observable({ on: remembered() });
export function setDevicePaused(on: boolean) {
  devicePause.on = on;
  try {
    if (on) localStorage.setItem(KEY, "1");
    else localStorage.removeItem(KEY);
  } catch { /* no storage: the server says it again */ }
}
/** The server's answer to a paused device; never one of those that clear the device. */
export const isDevicePaused = (error: string | undefined) => !!error && error.includes("device_paused");
