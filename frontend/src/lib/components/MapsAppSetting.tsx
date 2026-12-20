/** Settings → Appearance: "Default maps app" (Apple devices; elsewhere Navigate opens Google Maps). Apple: MapsAppSettingView. */
import { useId } from "react";
import { defaultMapsApp, setMapsApp, type MapsApp } from "#lib/maps-app";
import { useStore } from "#lib/store";
import { t } from "#lib/i18n";
import googleIcon from "./map-icons/googlemaps.svg";
import appleIcon from "./map-icons/apple.svg";
import "./LanguageSetting.css";

export default function MapsAppSetting() {
  useStore();
  const current = defaultMapsApp();
  const heading = useId();
  const options: { value: MapsApp; label: string; icon: string }[] = [
    { value: "google", label: t("chats.placeGoogleMaps"), icon: googleIcon },
    { value: "apple", label: t("chats.placeAppleMaps"), icon: appleIcon },
  ];
  return (
    <div className="language-setting maps-app-setting" role="group" aria-labelledby={heading} data-component="MapsAppSetting">
      <span className="language-setting-label" id={heading}>{t("settings.mapsApp")}</span>
      <div className="language-setting-options">
        {options.map(({ value, label, icon }) => (
          <button key={value} type="button" aria-pressed={current === value} data-maps-app={value} onClick={() => setMapsApp(value)}>
            <img src={icon} alt="" width={16} height={16} />{label}
          </button>
        ))}
      </div>
      <p className="language-setting-hint">{t("settings.mapsAppHint")}</p>
    </div>
  );
}
