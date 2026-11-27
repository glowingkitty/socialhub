/**
 * Demo filler: the generated sample population (`population.ts`) and the fixture people and
 * posts the live guest preview shows so the early app feels alive. Filler is never a real
 * connection: the shared circle order (`circle-order.ts`) puts it last ("Other people"), it never
 * counts as a mutual connection, never gets a met or close-friend treatment and never outranks
 * real people.
 *
 * This is the one place to remove it: set `DEMO_FILLER = false` and People, Posts and the
 * profile sections show only real data (the Apple app mirrors this in `DemoFiller.swift`).
 */
import type { Person } from "./types";

export const DEMO_FILLER = true;

const POPULATION_ID = /^example-person-[1-9]\d*$/;

export function isDemoFiller(person: Pick<Person, "id" | "dummy"> | undefined | null): boolean {
  return !!person && (person.dummy === true || POPULATION_ID.test(person.id));
}

/** Mark people as filler (copies; the source fixtures stay untouched). Empty once filler is off. */
export function asDemoFiller(people: Person[]): Person[] {
  return DEMO_FILLER ? people.map((person) => ({ ...person, dummy: true })) : [];
}
