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
import "./ProfileHeader.css";
import type { Person } from "#lib/types";
interface Props {
  person: Person;
  own?: boolean;
  pending?: boolean;
  onFollow: () => void;
  onMessage: () => void;
  onMeet: () => void;
  onEdit: () => void;
}
export default function ProfileHeader(props: Props) {
  useStore();
  const {
    person,
    own = false,
    pending = false,
    onFollow,
    onMessage,
    onMeet,
    onEdit,
  } = props;
  return (
    <>
      <section
        data-node-id={"144:1577"}
        className={["profile-header"].filter(Boolean).join(" ")}
        data-component="ProfileHeader"
      >
        <div
          aria-hidden={"true"}
          className={["header-circle"].filter(Boolean).join(" ")}
          data-component="ProfileHeader"
        ></div>
        <div
          className={["portrait-wrap"].filter(Boolean).join(" ")}
          data-component="ProfileHeader"
        >
          <img
            src={person.avatar}
            alt={person.name}
            width={170}
            height={170}
            className={["portrait"].filter(Boolean).join(" ")}
            data-component="ProfileHeader"
          />
          {person.connected ? (
            <>
              <span
                title={"Connected in this demo"}
                aria-label={"Connected in this demo"}
                className={["verified"].filter(Boolean).join(" ")}
                data-component="ProfileHeader"
              >
                ✓
              </span>
            </>
          ) : null}
        </div>
        <h1 data-component="ProfileHeader">{person.name}</h1>
        <p
          className={["description"].filter(Boolean).join(" ")}
          data-component="ProfileHeader"
        >
          {person.tagline}
        </p>
        <div
          className={["actions", own ? "own" : ""].filter(Boolean).join(" ")}
          data-component="ProfileHeader"
        >
          {own ? (
            <>
              <button
                onClick={onEdit}
                className={["main-action"].filter(Boolean).join(" ")}
                data-component="ProfileHeader"
              >
                Edit profile
              </button>
            </>
          ) : (
            <>
              <button
                aria-pressed={person.following}
                onClick={onFollow}
                className={["side-action"].filter(Boolean).join(" ")}
                data-component="ProfileHeader"
              >
                {person.following ? "Following" : "Follow"}
              </button>
              {person.connected ? (
                <>
                  <button
                    onClick={onMessage}
                    className={["main-action"].filter(Boolean).join(" ")}
                    data-component="ProfileHeader"
                  >
                    Message
                  </button>
                </>
              ) : (
                <>
                  {" "}
                  <button
                    onClick={onMeet}
                    disabled={pending}
                    className={["main-action"].filter(Boolean).join(" ")}
                    data-component="ProfileHeader"
                  >
                    {pending ? "Request sent" : "We have met"}
                  </button>
                </>
              )}
              {person.connected ? (
                <>
                  <button
                    aria-label={"Connection confirmed"}
                    onClick={onMeet}
                    className={["side-action"].filter(Boolean).join(" ")}
                    data-component="ProfileHeader"
                  >
                    We’ve met
                  </button>
                </>
              ) : (
                <>
                  {" "}
                  <button
                    onClick={onMessage}
                    className={["side-action"].filter(Boolean).join(" ")}
                    data-component="ProfileHeader"
                  >
                    Message
                  </button>
                </>
              )}
            </>
          )}
        </div>
      </section>
    </>
  );
}
