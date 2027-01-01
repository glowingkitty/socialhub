/**
 * Lockdown mode (docs/specs/lockdown.md). The switch lives only on this person's devices: in the
 * account's encrypted preferences record (Rust core `lockdown`, `lockdown_set`), or in this
 * browser for a guest. The server never learns it. Its effects are ordinary privacy settings that
 * anyone can change, sent one at a time through their normal calls (`lockdown_plan`).
 * Native: Lockdown.swift (kit) and LockdownSettingsView.swift.
 */
import { notify } from "./demo";
import { onReconnect } from "./offline";
import { t } from "#lib/i18n";
import { observable } from "./store";
import { REAL_BACKEND } from "./backend/mode";
import { privatePrefs } from "./secure-store";
import { showOwnDrawing } from "./drawn-pictures/own";

export type PlaceChoice = "keep" | "blur" | "delete";
/** One ordinary setting to change, with the normal core call a person changing it by hand uses. */
export interface PlanStep { setting: string; value: unknown; command: string; args: Record<string, unknown> }

const KEY = "socialhub-lockdown-v1";

export const lockdownState = observable<{ on: boolean; loaded: boolean; /** Some of its settings are still being changed. */ open: boolean }>({ on: readSaved(), loaded: !REAL_BACKEND, open: false });

/** Sealed with the other private values (lib/secure-store.ts): "lockdown on" never sits in the clear. */
function readSaved(): boolean {
  return privatePrefs.get(KEY)?.startsWith("on") ?? false;
}

/** A switch that isn't through yet: its direction, and the places choice until that is done. */
interface Open { on: boolean; places: PlaceChoice | "" }
/**
 * An account's value: "on"/"off", the open switch, the account. Every value is equally long, so the
 * sealed copy never shows which one it is.
 */
function saveLocal(on: boolean, open: Open | null = readOpen()) {
  lockdownState.on = on;
  lockdownState.open = !!open;
  const word = (value: boolean) => value ? "on " : "off";
  if (core) privatePrefs.set(KEY, `${word(on)} ${open ? word(open.on) : "-  "} ${(open?.places || "-").padEnd(6)} ${account()}`);
  else if (on) privatePrefs.set(KEY, "on");
  else privatePrefs.remove(KEY);
}

function readOpen(): Open | null {
  const saved = core ? privatePrefs.get(KEY) : null;
  if (!saved?.endsWith(` ${account()}`)) return null;
  const on = saved.slice(4, 7).trim();
  return on === "-" ? null : { on: on === "on", places: saved.slice(8, 14).trim().replace("-", "") as Open["places"] };
}

/** What someone in lockdown can't do (LD-18 to LD-20). */
export type LockdownReason = "comment" | "like" | "picture" | "post" | "project" | "request";
/** The reason shown right now by LockdownNotice. */
export const lockdownNotice = observable<{ reason: LockdownReason | null }>({ reason: null });
/**
 * True, and the "Not in lockdown mode" sheet opens, while lockdown is on. Decided on this device:
 * nothing is sent, so neither the server nor the other person learns why nothing happened.
 * A device that has never read the switch reads it first; `again` then does what was asked for.
 */
export function refusedInLockdown(reason: LockdownReason, again?: () => void): boolean {
  if (lockdownState.on) {
    lockdownNotice.reason = reason;
    return true;
  }
  if (lockdownKnown()) return false;
  void learnLockdown().then((known) => {
    if (!known) return;
    if (lockdownState.on) lockdownNotice.reason = reason;
    else again?.();
  });
  return true;
}
/** False until this device has read this account's switch once (just after a first sign-in). */
export const lockdownKnown = () => !core || lockdownState.on || !!privatePrefs.get(KEY)?.endsWith(` ${account()}`);
/** On, or an account whose switch this device hasn't read yet (a guest's is always here). */
export const lockdownMayBeOn = () => lockdownState.on || (account() !== "guest" && !lockdownKnown());
let learning: Promise<boolean> | null = null;
/** Reads the switch; without an answer nothing public goes out, and the person is told to try again. */
export function learnLockdown(): Promise<boolean> {
  return learning ??= loadLockdown().then(() => true, () => { notify(t("errors.fallback")); return false; }).finally(() => { learning = null; });
}

/** "phone" on touch-first small screens, otherwise "device" (web on a computer, Mac). */
export function deviceWord(): "phone" | "device" {
  try {
    return typeof matchMedia !== "undefined" && matchMedia("(pointer: coarse) and (max-width: 820px)").matches ? "phone" : "device";
  } catch {
    return "device";
  }
}

type Core = <T>(command: string, args: Record<string, unknown>) => Promise<T>;
let core: Core | null = null;
/** Switching off ends the own drawing: the live backend shows the face photo again, or asks for one. */
let ended = async () => showOwnDrawing(null);
let account = () => "guest";
/** The live backend registers its core call here (real.ts); the demo keeps the switch locally. */
export function registerLockdownCore(call: Core, signedIn: () => string | undefined, switchedOff: () => Promise<void>) {
  if (!REAL_BACKEND) return;
  core = call;
  ended = switchedOff;
  account = () => signedIn() ?? "guest";
  onReconnect(() => { if (readOpen()) void finishLockdown(); });
}

export async function loadLockdown(): Promise<boolean> {
  if (core) {
    try {
      saveLocal((await core<{ on: boolean }>("lockdown", {})).on);
    } finally {
      // Left over from before the page was closed.
      lockdownState.open = !!readOpen();
      if (lockdownState.open && !finishing) void finishLockdown();
    }
  }
  lockdownState.loaded = true;
  return lockdownState.on;
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
/** Random spacing between ordinary setting changes, so they don't arrive as one batch. */
const pause = () => wait(1500 + Math.random() * 6000);

/**
 * Turn lockdown on or off. `places` says what happens to existing meeting places and dates. The
 * ordinary settings follow one by one (`finishLockdown`), also after the page was closed.
 */
export async function setLockdown(on: boolean, places: PlaceChoice) {
  if (!core) {
    saveLocal(on);
    if (!on) await ended();
    return;
  }
  finishing = 0;
  // Kept before anything is sent: from here on the switch is either undone or finished.
  saveLocal(lockdownState.on, { on, places });
  try {
    await core("lockdown_set", { on, places });
    saveLocal(on, { on, places: "" });
  } catch (error) {
    // The switch itself may be saved although the answer got lost.
    const now = await core<{ on: boolean }>("lockdown", {}).then((view) => view.on, () => null);
    if (now !== on) {
      if (now !== null) saveLocal(now, null);
      throw error;
    }
    saveLocal(on);
  }
  if (!on) await ended().catch(() => {});
  void finishLockdown();
}

let runs = 0;
/** The run that is finishing a switch, 0 without one. */
let finishing = 0;
/** Sends what an open switch still needs, again and again with growing pauses until all of it is confirmed. */
async function finishLockdown() {
  const run = finishing = ++runs;
  const who = account();
  const current = () => finishing === run && account() === who;
  for (let round = 0; current(); round += 1) {
    if (await finishOnce(current).catch(() => false)) break;
    if (current()) await wait(Math.min(10_000 * 2 ** round, 300_000) * (1 + Math.random() / 2));
  }
  if (finishing === run) finishing = 0;
}

/** True when nothing is open any more. */
async function finishOnce(current: () => boolean): Promise<boolean> {
  const call = core!;
  const open = readOpen();
  // A guest has no settings on the server.
  if (!open || account() === "guest") return saveLocal(lockdownState.on, null), true;
  const { on } = await call<{ on: boolean }>("lockdown", {});
  if (!current()) return true;
  // Switched the other way since, here or on another device, or never saved.
  if (on !== open.on) return saveLocal(on, null), true;
  if (open.places) {
    await call("lockdown_set", { on, places: open.places });
    if (!current()) return true;
    saveLocal(on, { on, places: "" });
  }
  let failed = false;
  for (const step of await call<PlanStep[]>("lockdown_plan", { on })) {
    await pause();
    if (!current()) return true;
    await call(step.command, step.args).catch(() => { failed = true; });
  }
  if (failed) return false;
  // Done only when the settings themselves say so: the plan leaves out what it couldn't read.
  const seen = await call<{ listed?: boolean; message_requests?: boolean }>("discovery_settings", {});
  if (on && (seen.listed || seen.message_requests)) return false;
  if ((await call<PlanStep[]>("lockdown_plan", { on })).length) return false;
  if (current()) saveLocal(on, null);
  return true;
}
