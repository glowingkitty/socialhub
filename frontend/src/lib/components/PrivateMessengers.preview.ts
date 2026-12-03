import type { MessengerEntry } from "#lib/private-messengers";
import type { Person } from "#lib/types";

const person: Person = {
  id: "preview-robin", name: "Robin Example", handle: "robin",
  location: "", tagline: "", about: "", avatar: "", cover: "",
  connected: true, following: false, mutual: 0, interests: [],
};
const shared: MessengerEntry[] = [
  { id: "signal", field: "signal", value: "robin.42", href: null, shared: true },
  { id: "telegram", field: "telegram", value: "@robin_example", href: "https://t.me/robin_example", shared: true },
];

export default { person, shared };
