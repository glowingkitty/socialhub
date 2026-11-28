import { isProfileLink } from "./private-messengers";
import { REAL_BACKEND } from "./backend";
import { canViewPost } from "./circles";
import { demo, personById } from "./demo";
import { demoSettings } from "./demo-settings";
import type { Section } from "./types";
import { FILLER_MIXED } from "./demo-filler";

// Availability ignores search and filters so users can always recover from zero matches.
export function sectionHasItems(section: Section) {
  // The live build always lists the demo filler after the real data (demo-filler.ts).
  if (FILLER_MIXED && (section === "people" || section === "posts" || section === "events" || section === "spaces")) return true;
  switch (section) {
    case "people":
      return demo.contacts.some((contact) => !isProfileLink(contact, demo.people)) || (REAL_BACKEND
        ? demo.people.some((person) => person.id.startsWith("acct:") && (person.connected || person.following))
        : demo.people.length > 0 || demoSettings.nearbyPeople > 0);
    case "posts":
      return demo.posts.some((post) => canViewPost(post, personById(post.authorId), demo.me.id));
    case "events":
    case "spaces":
      return demo[section].length > 0;
    case "chats":
      return demo.conversations.length > 0;
    default:
      return false;
  }
}
