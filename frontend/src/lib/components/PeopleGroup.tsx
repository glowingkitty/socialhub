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
import type { ListGroup } from "#lib/list-groups";
import { t, type PlainMessageKey } from "#lib/i18n";

/**
 * circle-order.ts names its sections in canonical English (unit specs run it without the i18n
 * runtime); these are the shown texts. City names pass through unchanged.
 */
const CIRCLE_TEXT: Record<string, PlainMessageKey> = {
  "Close friends nearby": "people.circleCloseNearby", // i18n-ignore: canonical text
  "People you've met nearby": "people.circleMetNearby", // i18n-ignore: canonical text
  "Close friends in other cities": "people.circleCloseElsewhere", // i18n-ignore: canonical text
  "Close friends": "people.circleClose", // i18n-ignore: canonical text
  "People you've met in other cities": "people.circleMetElsewhere", // i18n-ignore: canonical text
  "People you've met": "people.circleMet", // i18n-ignore: canonical text
  "Other people": "people.circleOther", // i18n-ignore: canonical text
  "Other people nearby": "people.circleOtherNearby", // i18n-ignore: canonical text
  "Posts from close friends nearby": "people.circlePostsCloseNearby", // i18n-ignore: canonical text
  "Posts from people you've met nearby": "people.circlePostsMetNearby", // i18n-ignore: canonical text
  "Posts from close friends in other cities": "people.circlePostsCloseElsewhere", // i18n-ignore: canonical text
  "Posts from close friends": "people.circlePostsClose", // i18n-ignore: canonical text
  "Posts from people you've met in other cities": "people.circlePostsMetElsewhere", // i18n-ignore: canonical text
  "Posts from people you've met": "people.circlePostsMet", // i18n-ignore: canonical text
  "Posts from other people": "people.circlePostsOther", // i18n-ignore: canonical text
  "Posts from other people nearby": "people.circlePostsOtherNearby", // i18n-ignore: canonical text
  "Around the world": "people.aroundTheWorld", // i18n-ignore: canonical text
};

/** Shown text of a circle-order.ts heading (kicker or "Around the world" title). */
export function circleText(text: string): string {
  const key = CIRCLE_TEXT[text];
  return key ? t(key) : text;
}

/** A circle-order.ts group with its heading in the UI language (people and posts lists). */
export function translateCircleGroup<T>(group: ListGroup<T>): ListGroup<T> {
  if (!group.heading) return group;
  const { kicker, title } = group.heading;
  return { ...group, heading: { ...group.heading, title: circleText(title), ...(kicker ? { kicker: circleText(kicker) } : {}) } };
}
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
              {t("people.noMatchView")}
            </p>
          </>
        ) : null}
      </section>
    </>
  );
}
