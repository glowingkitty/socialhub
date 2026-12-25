/** Settings → Appearance: "Default maps app" (Apple devices; elsewhere Navigate opens Google Maps). Apple: MapsAppSettingView. */
import { defaultMapsApp, setMapsApp, type MapsApp } from "#lib/maps-app";
import { useStore } from "#lib/store";
import { t } from "#lib/i18n";
import googleIcon from "../map-icons/googlemaps.svg";
import appleIcon from "../map-icons/apple.svg";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsValueRow } from "../SettingsRow";

export default function MapsAppSetting() {
  useStore();
  const icon = (src: string) => <img src={src} alt="" width={22} height={22} />;
  return <SettingsValueRow icon={<SettingsGlyph name="map" />} label={t("settings.mapsApp")} testId="maps-app-setting"
    value={defaultMapsApp()} onChange={(value) => setMapsApp(value as MapsApp)}
    options={[
      { value: "google", label: t("chats.placeGoogleMaps"), icon: icon(googleIcon) },
      { value: "apple", label: t("chats.placeAppleMaps"), icon: icon(appleIcon) },
    ]} />;
}
