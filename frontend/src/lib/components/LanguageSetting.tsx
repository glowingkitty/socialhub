/** Settings → Appearance. Uses the same choice buttons as Apple’s LanguageSettingView. */
import { useId } from "react";
import { LANGUAGES, browserLanguage, languagePreference, setLanguagePreference, t, useLanguage } from "#lib/i18n";
import "./LanguageSetting.css";

export default function LanguageSetting() {
  useLanguage();
  const heading = useId();
  const preference = languagePreference() ?? "system";
  const system = LANGUAGES.find(({ code }) => code === browserLanguage())?.name ?? LANGUAGES[0].name;
  const options = [{ code: "system", name: t("language.systemWithCurrent", { language: system }) }, ...LANGUAGES];
  return (
    <div className="language-setting" role="group" aria-labelledby={heading} data-language-setting>
      <span className="language-setting-label" id={heading}>{t("language.label")}</span>
      <div className="language-setting-options">
        {options.map(({ code, name }) => (
          <button key={code} type="button" aria-pressed={preference === code} lang={code === "system" ? undefined : code}
            data-language-value={code} onClick={() => void setLanguagePreference(code === "system" ? null : code)}>
            {name}
          </button>
        ))}
      </div>
      <p className="language-setting-hint">{t("language.hint")}</p>
    </div>
  );
}
