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

/** Guests send files where the plans allow it. */
export const sendsFilesAsGuest = () => !!planLimits.value.fileBytes;

export async function loadPlanLimits() {
  if (!GUEST_PLUS) return;
  const limits = await backend().planLimits?.().catch(() => undefined); // asked again the next time
  // Only a change is told to the screens: a new object each time would draw, and ask, again and again.
  if (limits && JSON.stringify(limits) !== JSON.stringify(planLimits.value)) planLimits.value = limits;
}
