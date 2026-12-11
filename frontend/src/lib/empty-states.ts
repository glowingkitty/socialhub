// The empty text of the Events and Spaces lists (also the profile Events tab): "No … match your
// search." only while a search, an interest or a list filter is active; otherwise the plain
// "There are no … yet." (the section's + stays to create one). The maps show no message.
// Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/GatheringEmpty.swift
export type GatheringFilter = "all" | "going" | "interested" | "saved";

export function gatheringEmptyText(kind: "event" | "space", options: {
  search: string; filter: GatheringFilter | string; interests: readonly string[]; nothingText?: string;
}): string {
  if (options.filter === "going") return "You haven’t joined any matching events yet.";
  if (options.filter === "saved") return "You haven’t saved any matching communities yet.";
  const narrowed = !!options.search.trim() || options.interests.length > 0 || options.filter === "interested";
  if (narrowed) return kind === "event" ? "No events match your search." : "No communities match your search.";
  return options.nothingText ?? (kind === "event" ? "There are no events yet." : "There are no communities yet.");
}
