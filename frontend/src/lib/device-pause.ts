/** This device was paused: the account goes on on another one (Guest and Plus). Nothing here is cleared. */
import { observable } from "./store";

export const devicePause = observable({ on: false });
/** The server's answer to a paused device; never one of those that clear the device. */
export const isDevicePaused = (error: string | undefined) => !!error && error.includes("device_paused");
