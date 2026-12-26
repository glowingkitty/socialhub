/**
 * Lockdown mode (docs/specs/lockdown.md). The switch lives only on this person's devices: in the
 * account's encrypted preferences record (Rust core `lockdown`, `lockdown_set`), or in this
 * browser for a guest. The server never learns it. Its effects are ordinary privacy settings that
 * anyone can change, sent one at a time through their normal calls (`lockdown_plan`).
 * Native: Lockdown.swift (kit) and LockdownSettingsView.swift.
 */
import { notify } from "./demo";
import { t } from "#lib/i18n";
import { observable } from "./store";
import { REAL_BACKEND } from "./backend/mode";
import { privatePrefs } from "./secure-store";

export type PlaceChoice = "keep" | "blur" | "delete";
/** One ordinary setting to change, with the normal core call a person changing it by hand uses. */
export interface PlanStep { setting: string; value: unknown; command: string; args: Record<string, unknown> }

const KEY = "socialhub-lockdown-v1";

export const lockdownState = observable<{ on: boolean; loaded: boolean }>({ on: readSaved(), loaded: !REAL_BACKEND });

/** Sealed with the other private values (lib/secure-store.ts): "lockdown on" never sits in the clear. */
function readSaved(): boolean {
  return privatePrefs.get(KEY)?.startsWith("on") ?? false;
}

function saveLocal(on: boolean) {
  lockdownState.on = on;
  // An account's value names the account and is as long for "off" as for "on".
  if (core) privatePrefs.set(KEY, `${on ? "on " : "off"} ${account()}`);
  else if (on) privatePrefs.set(KEY, "on");
  else privatePrefs.remove(KEY);
}

/** What someone in lockdown can't do (LD-18 to LD-20). */
export type LockdownReason = "comment" | "like" | "picture" | "post" | "project";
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
let account = () => "guest";
/** The live backend registers its core call here (real.ts); the demo keeps the switch locally. */
export function registerLockdownCore(call: Core, signedIn: () => string | undefined) {
  if (!REAL_BACKEND) return;
  core = call;
  account = () => signedIn() ?? "guest";
}

export async function loadLockdown(): Promise<boolean> {
  if (core) {
    const view = await core<{ on: boolean }>("lockdown", {});
    saveLocal(view.on);
  }
  lockdownState.loaded = true;
  return lockdownState.on;
}

/** Random spacing between ordinary setting changes, so they don't arrive as one batch. */
const pause = () => new Promise((resolve) => setTimeout(resolve, 1500 + Math.random() * 6000));

/**
 * Turn lockdown on or off. `places` says what happens to existing meeting places and dates.
 * `apply` sends one ordinary setting through its normal call; the plan's steps go one by one.
 */
export async function setLockdown(on: boolean, places: PlaceChoice, apply?: (step: PlanStep) => Promise<void>) {
  if (core) {
    const call = core;
    apply ??= async (step) => { await call(step.command, step.args); };
    await core("lockdown_set", { on, places });
    const plan = await core<PlanStep[]>("lockdown_plan", { on });
    saveLocal(on);
    if (apply) void (async () => {
      for (const step of plan) {
        await pause();
        await apply(step).catch(() => undefined);
      }
    })();
    return;
  }
  saveLocal(on);
}
