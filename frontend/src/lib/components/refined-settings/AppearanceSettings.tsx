/**
 * Settings → Appearance (owner, 23 Dec 2026: readable at a glance): light or dark, colour palette
 * and People card style in "Look", then language and the default maps app. Every choice is a row
 * with its current value that opens the choices in a sheet. Native: DemoMenu `.appearance`.
 */
import { appearance, appearanceOptions, setAppearance } from "#lib/appearance";
import { t } from "#lib/i18n";
import { palettes } from "#lib/palettes";
import LanguageSetting from "./LanguageSetting";
import MapsAppSetting from "./MapsAppSetting";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSection, SettingsValueRow } from "../SettingsRow";

const THEME_ICONS = { light: "sun", dark: "moon", system: "auto" } as const;

export default function AppearanceSettings({ palette, onPalette, cards, onCards, mapsApp }: {
  palette: string; onPalette: (id: string) => void;
  cards: string; onCards: (style: string) => void;
  /** Offer the default maps app (devices with Apple Maps). */
  mapsApp: boolean;
}) {
  const swatch = (color: string) => <span className="settings-swatch" style={{ background: color }} />;
  return <>
    <SettingsSection icon="palette" title={t("settings.psLook")} testId="appearance-look">
      <SettingsValueRow icon={<SettingsGlyph name={THEME_ICONS[appearance.preference as keyof typeof THEME_ICONS] ?? "auto"} />}
        label={t("settings.psTheme")} testId="appearance-theme" value={appearance.preference} onChange={setAppearance}
        options={appearanceOptions.map((option) => ({ value: option.value, label: t(option.labelKey), icon: <SettingsGlyph name={THEME_ICONS[option.value as keyof typeof THEME_ICONS] ?? "auto"} /> }))} />
      <SettingsValueRow icon={swatch(palettes.find((p) => p.id === palette)?.swatch ?? "")} label={t("settings.colorPalette")} testId="appearance-palette"
        value={palette} onChange={onPalette}
        options={palettes.map((p) => ({ value: p.id, label: t(p.nameKey), detail: t(p.descriptionKey), icon: swatch(p.swatch) }))} />
      <SettingsValueRow icon={<SettingsGlyph name="card" />} label={t("settings.peopleCardStyle")} testId="appearance-cards"
        value={cards} onChange={onCards}
        options={[
          { value: "background", label: t("settings.psCardBackground"), detail: t("settings.cardBackgroundPortrait"), icon: <SettingsGlyph name="card" /> },
          { value: "portrait", label: t("settings.psCardPortrait"), detail: t("settings.cardFullPortrait"), icon: <SettingsGlyph name="card" /> },
        ]} />
    </SettingsSection>
    <SettingsSection icon="language" title={t("settings.psLanguageRegion")} testId="appearance-language" more={[
      { label: t("language.label"), text: t("language.hint") },
      ...(mapsApp ? [{ label: t("settings.mapsApp"), text: t("settings.mapsAppHint") }] : []),
    ]}>
      <LanguageSetting />
      {mapsApp ? <MapsAppSetting /> : null}
    </SettingsSection>
  </>;
}
