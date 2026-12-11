/**
 * Priority report reasons (owner decision 6 Dec 2026, fix 7; docs/specs/report-evidence.md
 * "Priority reports"): intimate-image abuse, fake images, impersonation and child safety. A
 * person reviews them first. The same words are used in the report dialog, the post report
 * sheet and the removal request form; the Apple app mirrors them in `ReportReasons.swift`.
 */
import type { RemovalReason, ReportCategory } from "./backend/types";
import type { MessageKey } from "./i18n";

export const INTIMATE_IMAGE: MessageKey = "moderation.reasonIntimateImage";
export const SEXTORTION: MessageKey = "moderation.reasonSextortion";
export const FAKE_IMAGE: MessageKey = "moderation.reasonFakeImage";
export const IMPERSONATION: MessageKey = "moderation.reasonImpersonation";
export const CHILD_SAFETY: MessageKey = "moderation.reasonChildSafety";

/** The priority reasons in the order they are shown (labels are message keys: `t(label)`). */
export const PRIORITY_REASONS: [Exclude<ReportCategory, "harassment" | "hate" | "violence" | "sexual" | "spam" | "other">, MessageKey][] = [
  ["intimate_image", INTIMATE_IMAGE],
  ["sextortion", SEXTORTION],
  ["fake_image", FAKE_IMAGE],
  ["impersonation", IMPERSONATION],
  ["child_safety", CHILD_SAFETY],
];

/** What a removal request can be about: the priority reasons and any other illegal content. */
export const REMOVAL_REASONS: [RemovalReason, MessageKey][] = [
  ...PRIORITY_REASONS,
  ["illegal_content", "moderation.reasonIllegalContent"],
];

/** The public address of the removal request form (no account needed). */
export const REMOVAL_REQUEST_PATH = "/removal-request";
