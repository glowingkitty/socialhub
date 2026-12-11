/**
 * The demo's connection requests (fixtures build, docs/specs/invite-links.md): a few fixture
 * people "say you've met". Accepting connects them in this browser; rejecting is silent and
 * lists them under Settings, where it can be undone. Nothing leaves the browser.
 */
import { demo, saveDemo } from "./demo";
import { avatarSrc } from "./media";
import type { PendingRequest } from "./social";

export const DEMO_REQUESTERS = ["amina", "sofia", "ellie"];
/** Where and how many days ago each demo requester says you met (fixture content, not UI text). */
export const DEMO_MET: Record<string, [place: string, daysAgo: number]> = {
  amina: ["Mauerpark flea market", 2], // i18n-ignore: fixture place name
  sofia: ["Climbing gym", 5], // i18n-ignore: fixture place name
  ellie: ["Kiez book swap", 1], // i18n-ignore: fixture place name
};

function view(id: string): PendingRequest | null {
  const person = demo.people.find((entry) => entry.id === id);
  if (!person) return null;
  const name = person.privateName || person.name.split(" ")[0];
  const [place, daysAgo] = DEMO_MET[id] ?? [];
  return {
    id: `demo-request-${id}`, personId: id, name, avatar: avatarSrc(person), photo: person.avatar ? avatarSrc(person) : undefined, via: "qr",
    place, sentAt: daysAgo === undefined ? undefined : new Date(Date.now() - daysAgo * 86_400_000).toISOString(),
  };
}
const personOf = (requestId: string) => requestId.replace(/^demo-request-/, "");

export function demoRequests(): PendingRequest[] {
  return DEMO_REQUESTERS.filter((id) => !demo.dismissedMeetingRequests.includes(id) && !demo.people.find((p) => p.id === id)?.connected)
    .map(view)
    .filter((request): request is PendingRequest => !!request);
}
export function demoRejected(): PendingRequest[] {
  return DEMO_REQUESTERS.filter((id) => demo.dismissedMeetingRequests.includes(id))
    .map(view)
    .filter((request): request is PendingRequest => !!request);
}
export function acceptDemoRequest(requestId: string) {
  const person = demo.people.find((entry) => entry.id === personOf(requestId));
  if (person) {
    person.connected = true;
    person.following = true;
  }
  saveDemo();
}
export function rejectDemoRequest(requestId: string) {
  const id = personOf(requestId);
  if (!demo.dismissedMeetingRequests.includes(id)) demo.dismissedMeetingRequests.push(id);
  saveDemo();
}
export function restoreDemoRequest(requestId: string) {
  const id = personOf(requestId);
  demo.dismissedMeetingRequests = demo.dismissedMeetingRequests.filter((entry) => entry !== id);
  saveDemo();
}
