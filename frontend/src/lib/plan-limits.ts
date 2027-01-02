/**
 * What this person's plan allows, guests included, as the server says it (`GET /me/limits`): for the
 * sheets at a real limit. Nothing is known, and nothing changes, while Guest and Plus is off.
 * Native: SocialHubKit `PlanLimits.swift`.
 */
import { backend } from "./backend";
import { GUEST_PLUS } from "./guest-plus";
import { observable } from "./store";

export interface PlanLimits {
  /** Without a paid plan. */
  free?: boolean;
  /** Most people in a group they start, they included. */
  groupMembers?: number;
  /** The same with Plus. */
  plusGroupMembers?: number;
  /** Largest file they may send in a chat; without it guests send none. */
  fileBytes?: number;
  plusFileBytes?: number;
}
export const planLimits = observable<{ value: PlanLimits }>({ value: {} });

/** Nothing was answered yet (just opened, or offline). */
const unknown = () => planLimits.value.free === undefined;

/** Guests send files where the plans allow it. Until that is known nobody is sent to sign up: `fitToPlan` and the core ask first. */
export const sendsFilesAsGuest = () => GUEST_PLUS && (unknown() || !!planLimits.value.fileBytes);

/** The limits, asked for now when nothing is known yet. */
export async function knownPlanLimits(): Promise<PlanLimits> {
  if (unknown()) await loadPlanLimits();
  return planLimits.value;
}

export async function loadPlanLimits() {
  if (!GUEST_PLUS) return;
  const limits = await backend().planLimits?.().catch(() => undefined); // asked again the next time
  // Only a change is told to the screens: a new object each time would draw, and ask, again and again.
  if (limits && JSON.stringify(limits) !== JSON.stringify(planLimits.value)) planLimits.value = limits;
}
