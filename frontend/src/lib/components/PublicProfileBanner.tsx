import { t } from "#lib/i18n";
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
        <strong data-component="PublicProfileBanner">SocialHub</strong>{/* i18n-ignore: brand name */}
        <p data-component="PublicProfileBanner">
          {t("profile.publicBannerLead")}
          <br data-component="PublicProfileBanner" />
          {t("profile.publicBannerPrivacy")}
        </p>
        <button
          onClick={onSignup}
          className={["signup"].filter(Boolean).join(" ")}
          data-component="PublicProfileBanner"
        >
          {t("people.guestSignUp")}
        </button>
        <button
          onClick={() =>
            document.getElementById("public-profile-info")?.showPopover()
          }
          className={["learn"].filter(Boolean).join(" ")}
          data-component="PublicProfileBanner"
        >
          {t("profile.publicBannerLearn")}
        </button>
        <div
          id={"public-profile-info"}
          popover="auto"
          data-component="PublicProfileBanner"
        >
          <h2 data-component="PublicProfileBanner">
            {t("profile.publicBannerMoreTitle")}
          </h2>
          <p data-component="PublicProfileBanner">
            {t("profile.publicBannerMoreBody")}
          </p>
          <button
            popoverTarget={"public-profile-info"}
            popoverTargetAction={"hide"}
            data-component="PublicProfileBanner"
          >
            {t("common.close")}
          </button>
        </div>
      </div>
    </>
  );
}
