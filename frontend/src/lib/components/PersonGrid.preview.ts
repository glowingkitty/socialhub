import { people } from "#lib/fixtures";
import type { Person } from "#lib/types";

export default {
  people: structuredClone(people.slice(0, 5)),
  label: "Going", // i18n-ignore: preview
  note: (person: Person) => (person.id === people[0].id ? "Host" : undefined), // i18n-ignore: preview
  onOpen: (person: Person) => document.dispatchEvent(new CustomEvent("preview-action", { detail: person.id })),
};
