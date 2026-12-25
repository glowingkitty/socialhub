import { t } from "#lib/i18n";
import { setStrangerPhotoProtection, useStrangerPhotoSetting } from "../ChatPhotoProtection";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSwitchRow } from "../SettingsRow";

export function ChatPhotoProtectionSetting() {
  return <SettingsSwitchRow icon={<SettingsGlyph name="photo" />} label={t("settings.psBlockNudes")} detail={t("settings.psBlockNudesDetail")}
    checked={useStrangerPhotoSetting()} testId="block-stranger-nudity" onChange={setStrangerPhotoProtection} />;
}
