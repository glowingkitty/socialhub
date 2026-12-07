/**
 * Settings → Appearance → Language: "System default" (the browser's language) or one of the app's
 * languages, each named in its own language. The Apple app mirrors this in `LanguageSettingView.swift`.
 */
import { LANGUAGES, browserLanguage, languagePreference, setLanguagePreference, t, useLanguage } from "#lib/i18n";

export default function LanguageSetting() {
  useLanguage();
  const preference = languagePreference();
  const system = LANGUAGES.find((l) => l.code === browserLanguage())?.name ?? LANGUAGES[0].name;
  return (
    <>
    <label className="sc-appshell" data-component="LanguageSetting">
      {t("language.label")}
      <select
        className="sc-appshell"
        aria-label={t("language.label")}
        value={preference ?? "system"}
        data-language-setting
        onChange={(e) => void setLanguagePreference(e.currentTarget.value === "system" ? null : e.currentTarget.value)}
      >
        <option value="system">{t("language.systemWithCurrent", { language: system })}</option>
        {LANGUAGES.map((l) => (
          <option key={l.code} value={l.code} lang={l.code}>{l.name}</option>
        ))}
      </select>
    </label>
    <p className="sc-appshell call-notice" data-component="LanguageSetting">{t("language.hint")}</p>
    </>
  );
}
