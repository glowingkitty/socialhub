/**
 * Which name to show (owner request, 29 Nov 2026). The own profile shows the private name large
 * with @username small below. Posts show the name their audience sees: met and close-friends
 * posts the author's private name, public posts (and posts opened by share link) the public
 * username, so strangers never see a private name.
 */
import type { Person, Post } from "./types";

export function usernameOf(person: Pick<Person, "handle">): string {
  return (person.handle ?? "").replace(/^@/, "");
}

export function privateNameOf(person: Pick<Person, "name" | "privateName">): string {
  return person.privateName || person.name;
}

export function postAuthorName(author: Pick<Person, "name" | "handle" | "privateName">, post: Pick<Post, "audience">, sharedLink = false): string {
  if (post.audience === "public" || sharedLink) return usernameOf(author) || author.name;
  return privateNameOf(author);
}
