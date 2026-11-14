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
import "./PublicProfileBanner.css";
interface Props {
  onSignup: () => void;
}
export default function PublicProfileBanner(props: Props) {
  useStore();
  const { onSignup } = props;
  return (
    <>
      <div
        className={["public-banner"].filter(Boolean).join(" ")}
        data-component="PublicProfileBanner"
      >
        <strong data-component="PublicProfileBanner">SocialHub</strong>
        <p data-component="PublicProfileBanner">
          Stay in touch with people you met.
          <br data-component="PublicProfileBanner" />
          With privacy, encryption &amp; no ads.
        </p>
        <button
          onClick={onSignup}
          className={["signup"].filter(Boolean).join(" ")}
          data-component="PublicProfileBanner"
        >
          Signup
        </button>
        <button
          onClick={() =>
            document.getElementById("public-profile-info")?.showPopover()
          }
          className={["learn"].filter(Boolean).join(" ")}
          data-component="PublicProfileBanner"
        >
          Click here to learn more
        </button>
        <div
          id={"public-profile-info"}
          popover="auto"
          data-component="PublicProfileBanner"
        >
          <h2 data-component="PublicProfileBanner">
            Meet, connect and stay in touch.
          </h2>
          <p data-component="PublicProfileBanner">
            This interactive UI uses sample people and browser-local data.
            Create a demo profile to explore the connected screens.
          </p>
          <button
            popoverTarget={"public-profile-info"}
            popoverTargetAction={"hide"}
            data-component="PublicProfileBanner"
          >
            Close
          </button>
        </div>
      </div>
    </>
  );
}
