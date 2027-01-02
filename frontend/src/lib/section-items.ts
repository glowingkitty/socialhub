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
    case "home":
      return true;
    case "people":
      // The live build always lists the public directory ("Around the world"), so People keeps
      // its search, filter and map controls before the first connection too, as on Apple
      // (AppShell.swift shows FloatingButtons in every section).
      if (REAL_BACKEND) return true;
      return demo.contacts.some((contact) => !isProfileLink(contact, demo.people))
        || demo.people.length > 0 || demoSettings.nearbyPeople > 0;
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
