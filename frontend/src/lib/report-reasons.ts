/**
 * More priority report reasons, next to threats and hate (owner decision 6 Dec 2026, fix 7; docs/specs/report-evidence.md
 * "Priority reports"): intimate-image abuse, fake images, impersonation and child safety. A
 * person reviews them first. The same words are used in the report dialog, the post report
 * sheet and the removal request form; the Apple app mirrors them in `ReportReasons.swift`.
 */
import type { RemovalReason, ReportCategory } from "./backend/types";
import type { PlainKey } from "./moderation-copy";

export const INTIMATE_IMAGE: PlainKey = "moderation.reasonIntimateImage";
export const SEXTORTION: PlainKey = "moderation.reasonSextortion";
export const FAKE_IMAGE: PlainKey = "moderation.reasonFakeImage";
export const IMPERSONATION: PlainKey = "moderation.reasonImpersonation";
export const CHILD_SAFETY: PlainKey = "moderation.reasonChildSafety";

/** The priority reasons in the order they are shown (labels are message keys: `t(label)`). */
export const PRIORITY_REASONS: [Exclude<ReportCategory, "harassment" | "hate" | "threat" | "violence" | "sexual" | "spam" | "other">, PlainKey][] = [
  ["intimate_image", INTIMATE_IMAGE],
  ["sextortion", SEXTORTION],
  ["fake_image", FAKE_IMAGE],
  ["impersonation", IMPERSONATION],
  ["child_safety", CHILD_SAFETY],
];

/** What a removal request can be about: the priority reasons and any other illegal content. */
export const REMOVAL_REASONS: [RemovalReason, PlainKey][] = [
  ...PRIORITY_REASONS,
  ["illegal_content", "moderation.reasonIllegalContent"],
];

/** The public address of the removal request form (no account needed). */
export const REMOVAL_REQUEST_PATH = "/removal-request";
