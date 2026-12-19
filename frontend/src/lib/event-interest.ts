/** Interested: set or cleared on one event, in the backend or (fixtures) in this browser. */
import { backend } from "./backend";
import type { EventItem } from "./types";

export async function setInterested(event: EventItem, interested: boolean) {
  const api = backend().events;
  if (!api?.interest) throw new Error("unavailable");
  await api.interest(event.id, interested, !!event.listingSource);
}
