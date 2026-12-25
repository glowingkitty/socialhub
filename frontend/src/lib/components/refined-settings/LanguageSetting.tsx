/** Settings → Appearance. Uses the same choice buttons as Apple’s LanguageSettingView. */
import { LANGUAGES, browserLanguage, languagePreference, setLanguagePreference, t, useLanguage } from "#lib/i18n";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsValueRow } from "../SettingsRow";

export default function LanguageSetting() {
  useLanguage();
  const preference = languagePreference() ?? "system";
  const system = LANGUAGES.find(({ code }) => code === browserLanguage())?.name ?? LANGUAGES[0].name;
  const options = [
    { value: "system", label: t("language.systemWithCurrent", { language: system }), icon: <SettingsGlyph name="auto" /> },
    ...LANGUAGES.map(({ code, name }) => ({ value: code, label: name, icon: <SettingsGlyph name="language" /> })),
  ];
  return <SettingsValueRow icon={<SettingsGlyph name="language" />} label={t("language.label")} testId="language-setting"
    value={preference} display={preference === "system" ? t("settings.psLanguageAuto") : undefined} options={options}
    onChange={(code) => void setLanguagePreference(code === "system" ? null : code)} />;
}
