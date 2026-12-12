// The Posts feed lists each post once and keeps every group key unique (owner bug, 12 Dec
// 2026: in the Apple app a post listed twice and repeated keys confused the feed's lazy stack;
// the web keys its rows the same way). A post already listed in an earlier group is left out,
// a group that ends up empty drops out, and a repeated key gets "#2", "#3"…
//
// Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/PostPaging.swift (`rows`).
import type { ListGroup } from "./list-groups";

export function uniqueFeedGroups<T extends { id: string }>(groups: ListGroup<T>[]): ListGroup<T>[] {
  const seen = new Set<string>();
  const keys = new Set<string>();
  const result: ListGroup<T>[] = [];
  for (const group of groups) {
    const items = group.items.filter((item) => !seen.has(item.id) && Boolean(seen.add(item.id)));
    if (!items.length) continue;
    let key = group.key;
    for (let suffix = 2; keys.has(key); suffix += 1) key = `${group.key}#${suffix}`;
    keys.add(key);
    result.push({ ...group, key, items });
  }
  return result;
}
