import { useState } from "react";
import BottomSheet from "./BottomSheet";
import GatheringAction from "./GatheringAction";
import { prefersAppleMaps } from "#lib/chat-place";
import { directionsLinks, type MapDestination } from "#lib/maps-directions";
import { defaultMapsApp } from "#lib/maps-app";
import { t } from "#lib/i18n";
import googleIcon from "./map-icons/googlemaps.svg";
import appleIcon from "./map-icons/apple.svg";
import "./NavigateAction.css";

/** "Navigate": Apple devices choose Apple Maps or Google Maps (the default maps app first), others open Google Maps. */
export default function NavigateAction({ place, apple = prefersAppleMaps(), trigger, children }: {
  place: MapDestination; apple?: boolean;
  /** A custom trigger (a map) instead of the button; `trigger` is its accessible name. */
  trigger?: string; children?: React.ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const links = directionsLinks(place);
  const appleLink = <a key="apple" href={links.apple} onClick={() => setOpen(false)}><img src={appleIcon} alt="" />{t("chats.placeAppleMaps")}</a>;
  const googleLink = <a key="google" href={links.google} target="_blank" rel="noopener noreferrer" onClick={() => setOpen(false)}><img src={googleIcon} alt="" />{t("chats.placeGoogleMaps")}</a>;
  if (!apple && children) return <a className="navigate-map" href={links.google} target="_blank" rel="noopener noreferrer" aria-label={trigger}>{children}</a>;
  if (!apple) return <GatheringAction icon="navigate" label={t("spaces.navigate")} href={links.google} />;
  return <>
    {children
      ? <button type="button" className="navigate-map" aria-label={trigger} aria-haspopup="dialog" onClick={() => setOpen(true)}>{children}</button>
      : <GatheringAction icon="navigate" label={t("spaces.navigate")} onClick={() => setOpen(true)} aria-haspopup="dialog" />}
    {open && <BottomSheet className="navigate-sheet" heading={t("spaces.navigate")} onClose={() => setOpen(false)}>
      {(defaultMapsApp() === "apple" ? [appleLink, googleLink] : [googleLink, appleLink])}
    </BottomSheet>}
  </>;
}
