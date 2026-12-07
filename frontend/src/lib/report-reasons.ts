/**
 * Priority report reasons (owner decision 6 Dec 2026, fix 7; docs/specs/report-evidence.md
 * "Priority reports"): intimate-image abuse, fake images, impersonation and child safety. A
 * person reviews them first. The same words are used in the report dialog, the post report
 * sheet and the removal request form; the Apple app mirrors them in `ReportReasons.swift`.
 */
import type { RemovalReason, ReportCategory } from "./backend/types";

export const INTIMATE_IMAGE = "Intimate image shared without consent";
export const SEXTORTION = "Threatening to share intimate images (sextortion)";
export const FAKE_IMAGE = "Fake or AI image of me";
export const IMPERSONATION = "Impersonation";
export const CHILD_SAFETY = "Child safety";

/** The priority reasons in the order they are shown. */
export const PRIORITY_REASONS: [Exclude<ReportCategory, "harassment" | "hate" | "violence" | "sexual" | "spam" | "other">, string][] = [
  ["intimate_image", INTIMATE_IMAGE],
  ["sextortion", SEXTORTION],
  ["fake_image", FAKE_IMAGE],
  ["impersonation", IMPERSONATION],
  ["child_safety", CHILD_SAFETY],
];

/** What a removal request can be about: the priority reasons and any other illegal content. */
export const REMOVAL_REASONS: [RemovalReason, string][] = [
  ...PRIORITY_REASONS,
  ["illegal_content", "Other illegal content"],
];

/** The public address of the removal request form (no account needed). */
export const REMOVAL_REQUEST_PATH = "/removal-request";
