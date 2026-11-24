import { Highlight } from "#lib/search";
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
import { avatarSrc, coverSrc } from "#lib/media";
interface Props {
  query?: string;
  row?: boolean;
  person: Person;
  onOpen: () => void;
  variant?: "public" | "private" | "portrait";
  mode?: "background" | "portrait";
}
export default function ProfileCard(props: Props) {
  useStore();
  const { person, query, row, onOpen, variant = "public", mode } = props;
  let displayName =
    variant === "private" ? person.privateName || person.name : person.name;
  let portraitReveal = (mode ?? demoSettings.profileCards) === "portrait";
  if (row) return (
    <button type="button" className="profile-row" aria-label={`View ${displayName}'s profile`} onClick={onOpen}>
      <img className="avatar" src={avatarSrc(person)} alt="" width={48} height={48} loading="lazy" />
      <span><strong><Highlight text={displayName} query={query} /></strong><small>{person.tagline}</small></span>
    </button>
  );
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
        ]
          .filter(Boolean)
          .join(" ")}
        data-component="ProfileCard"
      >
        <img
          loading={"lazy"}
          decoding={"async"}
          src={coverSrc(person)}
          alt={""}
          className={["cover"].filter(Boolean).join(" ")}
          data-component="ProfileCard"
        />
        {!portraitReveal ? (
          <>
            <img
              loading={"lazy"}
              decoding={"async"}
              src={coverSrc(person)}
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
        <img
          loading={"lazy"}
          decoding={"async"}
          src={avatarSrc(person)}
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
          <strong data-component="ProfileCard"><Highlight text={displayName} query={query} /></strong>
        </div>
      </button>
    </>
  );
}
