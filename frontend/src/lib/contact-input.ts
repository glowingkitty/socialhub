/**
 * Classifies the one add-contact field ("Search SocialHub username"): a platform
 * link, a SocialHub profile link, a bare username or phone number (platform
 * unclear), or free text that only searches SocialHub people. UI prototype logic;
 * production parsing belongs in the shared Rust core.
 */
import { looksTyped, parseContactLink, type ParsedContactLink } from "./contact-links";
import type { Person } from "./types";

export type ContactInput =
  | { kind: "empty" }
  | { kind: "socialhub-link"; person: Person }
  | { kind: "link"; parsed: ParsedContactLink }
  | { kind: "phone"; value: string; phone: string; matches: Person[] }
  | { kind: "handle"; value: string; matches: Person[] }
  | { kind: "text"; value: string; matches: Person[] };

const SOCIALHUB_HOSTS = new Set(["socialhub-ui-demo.vercel.app", "127.0.0.1", "localhost"]);

/** SocialHub people whose name or username contains the query (case-insensitive). */
export function searchSocialHub(query: string, people: Person[], limit = 5): Person[] {
  const needle = query.trim().replace(/^@/, "").toLocaleLowerCase("en");
  if (needle.length < 2) return [];
  return people
    .filter((person) => person.id !== "me" && `${person.name} ${person.handle}`.toLocaleLowerCase("en").includes(needle))
    .slice(0, limit);
}

/** A person from a SocialHub profile link (this demo's `?person=<id>` share links). */
export function socialHubPerson(text: string, people: Person[], origin?: string): Person | undefined {
  let url: URL;
  try {
    url = new URL(text.trim());
  } catch {
    return undefined;
  }
  const known = SOCIALHUB_HOSTS.has(url.hostname) || (!!origin && url.origin === origin);
  const id = url.searchParams.get("person");
  return known && id ? people.find((person) => person.id === id) : undefined;
}

export function phoneFrom(text: string): string | undefined {
  const compact = text.trim().replace(/[\s().-]/g, "").replace(/^00/, "+");
  return /^\+\d{6,15}$/.test(compact) ? compact : undefined;
}

export function classifyContactInput(text: string, people: Person[], origin?: string): ContactInput {
  const value = text.trim();
  if (!value) return { kind: "empty" };
  const person = socialHubPerson(value, people, origin);
  if (person) return { kind: "socialhub-link", person };
  if (looksTyped(value)) {
    const phone = phoneFrom(value);
    if (phone) return { kind: "phone", value, phone, matches: [] };
    // Local numbers without a country code still offer the app buttons (which explain the format).
    if (!/\s/.test(value) || /^[\d\s()-]{5,}$/.test(value)) return { kind: "handle", value, matches: searchSocialHub(value, people) };
    return { kind: "text", value, matches: searchSocialHub(value, people) };
  }
  const parsed = parseContactLink(value);
  if (parsed && parsed.platform !== "text") return { kind: "link", parsed };
  return { kind: "text", value, matches: searchSocialHub(value, people) };
}
