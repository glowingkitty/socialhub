/**
 * Which message namespaces load when (docs/i18n.md "Namespaces"). Core namespaces load with the
 * app shell before the first render; a section's namespaces load before it first shows (and the
 * first section's before the first render). Anything else loads on first use or when idle.
 * A new namespace needs an entry here only if it should load early.
 */
export const CORE_NAMESPACES: readonly string[] = ["common", "language", "shell", "settings", "onboarding", "errors", "notifications", "pwa", "history", "a11y"];

export const SECTION_NAMESPACES: Readonly<Record<string, readonly string[]>> = {
  home: ["home", "people", "events", "chats", "calls", "notifications", "checkins"],
  people: ["people", "requests", "profile", "pictures", "checkins", "invites"],
  add_contact: ["addContact", "verification", "people"],
  posts: ["posts", "composer", "moderation"],
  events: ["events", "places"],
  spaces: ["spaces", "events", "places"],
  chats: ["chats", "groups", "calls", "pictures", "invites"],
  profile: ["profile", "interests", "story", "posts", "pictures"],
};
