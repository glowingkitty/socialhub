import { social } from "./social";

export function incomingMetRequest(personId: string) {
  return social.incoming.find((request) => request.via === "chat" && request.personId === personId);
}

export function askedToMeet(personId: string): boolean {
  return social.outgoing.some((request) => request.via === "chat" && request.personId === personId);
}
