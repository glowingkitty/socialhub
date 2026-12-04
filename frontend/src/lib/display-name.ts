/**
 * Which name to show (owner request, 29 Nov 2026). The own profile shows the private name large
 * with @username small below. The author sees their private name on their own posts. Other
 * readers see the name for their audience, with public posts and share links using the username.
 */
import type { Person, Post } from "./types";

export function usernameOf(person: Pick<Person, "handle">): string {
  return (person.handle ?? "").replace(/^@/, "");
}

export function privateNameOf(person: Pick<Person, "name" | "privateName">): string {
  return person.privateName || person.name;
}

export function postAuthorName(author: Pick<Person, "name" | "handle" | "privateName">, post: Pick<Post, "audience">, sharedLink = false, own = false): string {
  if (own && !sharedLink) return privateNameOf(author);
  if (post.audience === "public" || sharedLink) return usernameOf(author) || author.name;
  return privateNameOf(author);
}
