import type { Person } from "#lib/types";
import ProfileCard from "./ProfileCard";

interface Props {
  people: Person[];
  /** The small line under a name ("Host", where you met them). */
  note?: (person: Person) => string | undefined;
  onOpen: (person: Person) => void;
  /** What these people have in common, for screen readers. */
  label: string;
}

/** The refined design's people beside each other: who's going, who is part of a space, who you both met. */
export default function PersonGrid({ people, note, onOpen, label }: Props) {
  return <div className="person-grid" data-component="PersonGrid">
    <ul aria-label={label}>
      {people.map((person) => <li key={person.id}><ProfileCard person={person} firstNameOnly mode="portrait" note={note?.(person)} onOpen={() => onOpen(person)} /></li>)}
    </ul>
  </div>;
}
