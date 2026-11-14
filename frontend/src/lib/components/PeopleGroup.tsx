import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./PeopleGroup.css";
import type { Person } from "#lib/types";
import ProfileCard from "./ProfileCard";
interface Props {
  title: string;
  eyebrow?: string;
  people: Person[];
  onOpen: (id: string) => void;
}
export default function PeopleGroup(props: Props) {
  useStore();
  const { title, eyebrow = "", people, onOpen } = props;
  return (
    <>
      <section
        className={["people-group"].filter(Boolean).join(" ")}
        data-component="PeopleGroup"
      >
        <header data-component="PeopleGroup">
          {eyebrow ? (
            <>
              <p data-component="PeopleGroup">{eyebrow}</p>
            </>
          ) : null}
          <h2 data-component="PeopleGroup">{title}</h2>
        </header>
        <div
          className={["people-grid"].filter(Boolean).join(" ")}
          data-component="PeopleGroup"
        >
          {people.map((person, index) => (
            <Fragment key={index}>
              <ProfileCard
                person={person}
                onOpen={() => onOpen(person.id)}
              ></ProfileCard>
            </Fragment>
          ))}
        </div>
        {!people.length ? (
          <>
            <p
              className={["empty"].filter(Boolean).join(" ")}
              data-component="PeopleGroup"
            >
              No people match this view.
            </p>
          </>
        ) : null}
      </section>
    </>
  );
}
