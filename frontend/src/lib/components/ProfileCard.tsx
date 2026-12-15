import DummyLabel from "./DummyLabel";
import { AiLabel } from "./MediaBadges";
import { t } from "#lib/i18n";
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
import { useAvatarSrc } from "#lib/use-avatar-src";
import { displayProfileBackground, cropStyle } from "#lib/profile-backgrounds";
interface Props {
  query?: string;
  dummy?: boolean;
  firstNameOnly?: boolean;
  compact?: boolean;
  person: Person;
  onOpen: () => void;
  variant?: "public" | "private" | "portrait";
  mode?: "background" | "portrait";
}
export default function ProfileCard(props: Props) {
  useStore();
  const { person, query, onOpen, variant = "public", mode } = props;
  const fullName =
    variant === "private" ? person.privateName || person.name : person.name;
  const displayName = props.firstNameOnly ? fullName.trim().split(/\s+/)[0] : fullName;
  // Every People card (saved contacts, directory entries, dummies) shows the large profile
  // picture by default; pointer hover shrinks it into the corner to reveal the background.
  // The shared resolver only decides which background is revealed.
  const portraitReveal = (mode ?? demoSettings.profileCards) === "portrait";
  const background = displayProfileBackground(person);
  // The picture fills most of the card: the medium size (docs/specs/profile-images.md "Sizes").
  const portrait = useAvatarSrc(person, "medium");
  // AI labels (owner, 5 Dec 2026): a background at the card's top centre, the (public) picture
  // centred at its bottom, just above the name.
  const backgroundAi = !!background?.ai && !background.generated;
  return (
    <>
      <button
        data-pinch-open
        onClick={onOpen}
        aria-label={[t("profile.a11yViewProfile", { name: fullName }), person.avatarAi ? t("profile.a11yPictureAiSuffix") : "", backgroundAi ? t("profile.a11yBackgroundAiSuffix") : "", props.dummy ? t("profile.a11yDummySuffix") : ""].join("")}
        aria-description={person.guest ? t("profile.guestTag") : undefined}
        data-node-id={"3:334"}
        className={[
          "profile-card card",
          props.firstNameOnly ? "people-card" : "",
          props.compact ? "people-card-compact" : "",
          variant === "private" ? "private-profile" : "",
          variant === "portrait" ? "portrait-profile" : "",
          portraitReveal ? "portrait-reveal" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        data-component="ProfileCard"
      >
        {/* The background (real accounts: the one this viewer sees, with its card crop; demo
            people: their cover). None: the card's surface colour. */}
        {background ? (
          <>
            <img
              loading={"lazy"}
              decoding={"async"}
              src={background.card}
              alt={""}
              style={cropStyle(background.crop.card)}
              className={["cover"].filter(Boolean).join(" ")}
              data-component="ProfileCard"
            />
            {!portraitReveal && !background.generated ? (
              <img
                loading={"lazy"}
                decoding={"async"}
                src={background.card}
                alt={""}
                style={cropStyle(background.crop.card)}
                className={["cover cover-monochrome"].filter(Boolean).join(" ")}
                data-component="ProfileCard"
              />
            ) : null}
          </>
        ) : null}
        <div
          className={["shade"].filter(Boolean).join(" ")}
          data-component="ProfileCard"
        ></div>
        <img
          loading={"lazy"}
          decoding={"async"}
          src={portrait}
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
        {backgroundAi ? <AiLabel compact className="background-ai" /> : null}
        {props.dummy ? <DummyLabel overlay /> : null}
        <div
          className={["identity"].filter(Boolean).join(" ")}
          data-component="ProfileCard"
        >
          {person.avatarAi ? <AiLabel compact className="portrait-ai" /> : null}
          <strong data-component="ProfileCard"><Highlight text={displayName} query={query} /></strong>
          {person.guest && <span className="card-guest-status" data-component="ProfileCard">{t("profile.guestTag")}</span>}
        </div>
      </button>
    </>
  );
}
