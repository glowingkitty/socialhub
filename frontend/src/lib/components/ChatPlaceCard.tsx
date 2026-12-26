import { mapLinks, prefersAppleMaps, type ChatPlace } from "#lib/chat-place";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import ChatPlaceLook from "./ChatPlaceLook";
import googleIcon from "./map-icons/googlemaps.svg";
import appleIcon from "./map-icons/apple.svg";
import osmIcon from "./map-icons/openstreetmap.svg";
import "./ChatPlaceCard.css";

export default function ChatPlaceCard({ place, apple = prefersAppleMaps() }: { place: ChatPlace; apple?: boolean }) {
  const links = mapLinks(place, apple);
  const locality = [place.postcode, place.city].filter(Boolean).join(" ");
  if (REFINED) return <ChatPlaceLook place={{ name: place.name, category: place.category, source: "nearby" }}
    detail={[place.street_address, locality].filter(Boolean).join(", ") || undefined}
    destination={{ name: place.name, address: [place.street_address, locality].filter(Boolean).join(", "), latitude: place.latitude, longitude: place.longitude }} />;
  return <div className="chat-place-card" data-component="ChatPlaceCard">
    <strong>{place.name}</strong>
    {place.category && <span className="chat-place-category">{place.category}</span>}
    {(place.street_address || locality) && <div className="chat-place-address">
      {place.street_address && <span>{place.street_address}</span>}
      {locality && <span>{locality}</span>}
    </div>}
    <div className="chat-place-actions">
      <a href={links.google} target="_blank" rel="noopener noreferrer"><img src={googleIcon} alt="" />{t("chats.placeGoogleMaps")}</a>
      {links.apple
        ? <a href={links.apple} target="_blank" rel="noopener noreferrer"><img src={appleIcon} alt="" />{t("chats.placeAppleMaps")}</a>
        : <a href={links.osm} target="_blank" rel="noopener noreferrer"><img src={osmIcon} alt="" />{t("chats.placeOpenStreetMap")}</a>}
    </div>
  </div>;
}
