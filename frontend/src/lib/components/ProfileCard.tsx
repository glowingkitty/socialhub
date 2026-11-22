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
import "./ProfileCard.css";
import type { Person } from "#lib/types";
import { demoSettings } from "#lib/demo-settings";
import { CloseFriendBadge, isCloseFriend } from "./CloseFriend";
interface Props {
  person: Person;
  onOpen: () => void;
  variant?: "public" | "private" | "portrait";
  mode?: "background" | "portrait";
}
export default function ProfileCard(props: Props) {
  useStore();
  const { person, onOpen, variant = "public", mode } = props;
  let displayName =
    variant === "private" ? person.privateName || person.name : person.name;
  let portraitReveal = (mode ?? demoSettings.profileCards) === "portrait";
  return (
    <>
      <button
        onClick={onOpen}
        aria-label={`View ${displayName}'s profile`}
        data-node-id={"3:334"}
        className={[
          "profile-card card",
          variant === "private" ? "private-profile" : "",
          variant === "portrait" ? "portrait-profile" : "",
          portraitReveal ? "portrait-reveal" : "",
          isCloseFriend(person) ? "close-friend" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        data-component="ProfileCard"
      >
        <img
          loading={"lazy"}
          decoding={"async"}
          src={person.cover}
          alt={""}
          className={["cover"].filter(Boolean).join(" ")}
          data-component="ProfileCard"
        />
        {!portraitReveal ? (
          <>
            <img
              loading={"lazy"}
              decoding={"async"}
              src={person.cover}
              alt={""}
              className={["cover cover-monochrome"].filter(Boolean).join(" ")}
              data-component="ProfileCard"
            />
          </>
        ) : null}
        <div
          className={["shade"].filter(Boolean).join(" ")}
          data-component="ProfileCard"
        ></div>
        {isCloseFriend(person) ? <CloseFriendBadge size={24} label="Close friend" className="card-close-friend" /> : null}
        <img
          loading={"lazy"}
          decoding={"async"}
          src={person.avatar}
          alt={""}
          className={["portrait"].filter(Boolean).join(" ")}
          data-component="ProfileCard"
        />
        {portraitReveal ? (
          <>
            <div
              className={["portrait-shade"].filter(Boolean).join(" ")}
              data-component="ProfileCard"
            ></div>
          </>
        ) : null}
        <div
          className={["identity"].filter(Boolean).join(" ")}
          data-component="ProfileCard"
        >
          <strong data-component="ProfileCard">{displayName}</strong>
        </div>
        {person.connected ? (
          <>
            <span
              className={["met"].filter(Boolean).join(" ")}
              data-component="ProfileCard"
            >
              We’ve met
            </span>
          </>
        ) : null}
      </button>
    </>
  );
}
