/**
 * "You've both met": the people both you and a profile's owner are actually connected with.
 * Close friends and people you've met count the same here, so nothing hints at close-friend
 * status (which stays private to you). Demo filler never counts.
 *
 * Real accounts: the profile owner's device sends you salted hashes of its connections inside
 * its end-to-end encrypted peer card; your device matches them against your own connections and
 * the core returns the matches (`peer_cards_sync` → `mutuals`, docs/specs/rate-limits.md). The
 * server never sees either list. Fixtures: the pairs in `fixtureConnections`.
 */
import { relationOf } from "./circle-order";
import { isDemoFiller } from "./demo-filler";
import { fixtureConnections } from "./fixtures";
import type { Person } from "./types";

function fixtureIds(id: string): string[] {
  return fixtureConnections.flatMap(([a, b]) => (a === id ? [b] : b === id ? [a] : []));
}

export function mutualConnections(person: Person | undefined, people: Person[]): Person[] {
  if (!person || person.id === "me" || isDemoFiller(person)) return [];
  const ids = new Set(person.mutualIds ?? fixtureIds(person.id));
  return people.filter((other) => other.id !== person.id && ids.has(other.id) && relationOf(other) !== "other");
}
