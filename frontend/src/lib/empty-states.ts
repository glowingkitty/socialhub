// The empty text of the Events and Spaces lists (also the profile Events tab): "No … match your
// search." only while a search, an interest or a list filter is active; otherwise the plain
// "There are no … yet." (the section's + stays to create one). The maps show no message.
// Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/GatheringEmpty.swift
import { t } from "#lib/i18n";

export type GatheringFilter = "all" | "going" | "interested" | "saved";

export function gatheringEmptyText(kind: "event" | "space", options: {
  search: string; filter: GatheringFilter | string; interests: readonly string[]; nothingText?: string;
  /** Another filter (when, distance, type …) is on. */
  narrowed?: boolean;
}): string {
  if (options.filter === "going") return t("events.emptyGoing");
  if (options.filter === "saved") return t("spaces.emptySaved");
  const narrowed = !!options.search.trim() || options.interests.length > 0 || options.narrowed || options.filter === "interested";
  if (narrowed) return kind === "event" ? t("events.emptyNoMatch") : t("spaces.emptyNoMatch");
  return options.nothingText ?? (kind === "event" ? t("events.emptyNone") : t("spaces.emptyNone"));
}
