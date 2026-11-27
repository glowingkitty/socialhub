import { observable } from "./store";
import { examplePopulation } from "./population";
import { DEMO_FILLER } from "./demo-filler";
import type { Person } from "./types";

const originals = examplePopulation(480);
const generated = observable<Person[]>(structuredClone(originals));
const inspected = new Set<string>();
export function populationPeople(saved: Person[], count: number): Person[] {
  const existing = new Set(saved.map((person) => person.id));
  return [
    ...saved,
    ...(DEMO_FILLER ? generated.slice(0, count) : []).filter((person) => !existing.has(person.id)),
  ];
}
export function generatedPersonById(id: string): Person | undefined {
  const person = generated.find((person) => person.id === id);
  if (person) inspected.add(id);
  return person;
}
/** Persist only inspected examples with actual edits; navigation never stores the pool. */
export function changedPopulationPeople(saved: Person[]): Person[] {
  const existing = new Set(saved.map((person) => person.id));
  return [...inspected].flatMap((id) => {
    if (existing.has(id)) return [];
    const index = generated.findIndex((person) => person.id === id),
      person = generated[index];
    return JSON.stringify(person) !== JSON.stringify(originals[index])
      ? [person]
      : [];
  });
}
export function resetPopulation() {
  generated.splice(0, generated.length, ...structuredClone(originals));
  inspected.clear();
}
