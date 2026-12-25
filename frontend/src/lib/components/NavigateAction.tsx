import { useState } from "react";
import BottomSheet from "./BottomSheet";
import GatheringAction from "./GatheringAction";
import Lucide from "./Lucide";
import MapPreview from "./MapPreview";
import "./RoundButton.css";
import { REFINED } from "#lib/refined";
import { prefersAppleMaps } from "#lib/chat-place";
import { directionsLinks, type MapDestination } from "#lib/maps-directions";
import { defaultMapsApp } from "#lib/maps-app";
import { t } from "#lib/i18n";
import googleIcon from "./map-icons/googlemaps.svg";
import appleIcon from "./map-icons/apple.svg";
import "./NavigateAction.css";

/** "Navigate": Apple devices choose Apple Maps or Google Maps (the default maps app first), others open Google Maps. */
export default function NavigateAction({ place, apple = prefersAppleMaps(), trigger, children, distance, round }: {
  place: MapDestination; apple?: boolean;
  /** A custom trigger (a map) instead of the button; `trigger` is its accessible name. */
  trigger?: string; children?: React.ReactNode;
  /** The refined design's round button: 60 with the distance under its icon, 44 on a map card. */
  round?: 60 | 44;
  /** "2.1 km" */
  distance?: string;
}) {
  const [open, setOpen] = useState(false);
  const links = directionsLinks(place);
  const appleLink = <a key="apple" href={links.apple} onClick={() => setOpen(false)}><img src={appleIcon} alt="" />{t("chats.placeAppleMaps")}</a>;
  const googleLink = <a key="google" href={links.google} target="_blank" rel="noopener noreferrer" onClick={() => setOpen(false)}><img src={googleIcon} alt="" />{t("chats.placeGoogleMaps")}</a>;
  if (REFINED && round) {
    const label = distance ? t("spaces.navigateAway", { distance }) : t("spaces.navigate");
    const look = { className: "round-button soft navigate-round", style: { width: round, height: round }, title: label, "aria-label": label };
    const inside = <><Lucide name="navigation" size={round === 60 ? distance ? 22 : 26 : 20} filled />{distance && round === 60 ? <span aria-hidden="true">{distance}</span> : null}</>;
    const tile = (app: "apple" | "google", text: string) => <a key={app} className="navigate-tile" href={links[app]} onClick={() => setOpen(false)}
      {...(app === "google" ? { target: "_blank", rel: "noopener noreferrer" } : {})}><Lucide name={app === "apple" ? "map" : "map-pinned"} size={30} />{text}</a>;
    const tiles = [tile("apple", t("chats.placeAppleMaps")), tile("google", t("chats.placeGoogleMaps"))];
    // One maps app needs no question.
    if (!apple) return <a {...look} href={links.google} target="_blank" rel="noopener noreferrer" data-component="RoundButton">{inside}</a>;
    return <>
      <button type="button" {...look} aria-haspopup="dialog" onClick={() => setOpen(true)} data-component="RoundButton">{inside}</button>
      {open && <BottomSheet className="navigate-sheet refined" heading={distance ? t("spaces.distanceTo", { distance, name: place.name }) : place.name} note={place.address === place.name ? undefined : place.address}
        picture={typeof place.latitude === "number" && typeof place.longitude === "number" ? <MapPreview latitude={place.latitude} longitude={place.longitude} passive /> : undefined}
        tint="#24707a" onClose={() => setOpen(false)}>
        <div className="navigate-tiles">{defaultMapsApp() === "apple" ? tiles : tiles.reverse()}</div>
      </BottomSheet>}
    </>;
  }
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
