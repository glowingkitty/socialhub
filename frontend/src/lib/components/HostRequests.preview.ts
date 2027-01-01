import type { EventAttendee } from "#lib/backend/types";
import { events } from "#lib/fixtures";

const NAMES = ["Robin", "Elif", "Ravi", "Noa", "Mila", "Sam", "Kim", "Ada"];
const people = (count: number): EventAttendee[] => Array.from({ length: count }, (_, n) => ({
  id: `guest-${n}`, name: NAMES[n % NAMES.length], status: "going", approval: "pending", guest: true, at: new Date(Date.now() - (2 * n + 2) * 60_000).toISOString(),
}));
const props = (count: number) => ({
  event: events[0].id, onClose: () => window.dispatchEvent(new CustomEvent("preview-action", { detail: "close" })),
  preview: { people: people(count), joining: { who: "everyone" as const, waiting: count, rushUntil: null } },
});
export default props(24);
export const variants = { one: props(1), two: props(2) };
export const layout = "fill";
