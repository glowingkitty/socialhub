import type { MessengerEntry } from "#lib/private-messengers";
import type { Person } from "#lib/types";

const person: Person = {
  id: "preview-robin", name: "Robin Example", handle: "robin",
  location: "", tagline: "", about: "", avatar: "", cover: "",
  connected: true, following: false, mutual: 0, interests: [],
};
const shared: MessengerEntry[] = [
  { id: "signal", field: "signal", value: "robin.42", href: null, shared: true },
  { id: "email", field: "email", value: "robin@example.com", href: "mailto:robin@example.com", shared: true },
  { id: "bluesky", field: "other", profilePlatform: "bluesky", value: "robin.example.com", href: "https://bsky.app/profile/robin.example.com", shared: true },
  { id: "mastodon", field: "other", profilePlatform: "mastodon", value: "@robin@mastodon.social", href: "https://mastodon.social/@robin", shared: true },
  { id: "telegram", field: "telegram", value: "@robin_example", href: "https://t.me/robin_example", shared: true },
];

export default { person, shared };
export const variants = {
  imported: { person: undefined, shared: [], contact: {
    id: "imported-preview", imported: true, name: "Robin Example", phone: "+49 151 5550101",
    email: "", notes: "",
    accounts: [{
      id: "saved-username", platform: "signal", kind: "username", raw: "robin.42",
      label: "robin.42", href: null, via: "typed", addedAt: "",
    }],
  } },
};
