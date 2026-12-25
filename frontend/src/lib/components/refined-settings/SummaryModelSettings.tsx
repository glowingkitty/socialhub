/**
 * Settings → AI (owner, 23 Dec 2026: readable at a glance): show AI summaries, and whether this
 * browser makes them with its own model. Native: DemoMenu `.ai` (SummaryModelSettingsView).
 */
import { t } from "#lib/i18n";
import { setBrowserSummaryEnabled, setSummariesShown, useBrowserSummaryEnabled, useSummariesShown } from "#lib/summaries";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSection, SettingsSwitchRow } from "../SettingsRow";

export default function SummaryModelSettings() {
  const enabled = useBrowserSummaryEnabled();
  const shown = useSummariesShown();
  return (
    <SettingsSection icon="chip" title={t("settings.psSummaries")} testId="ai-summaries">
      <SettingsSwitchRow icon={<SettingsGlyph name="doc" />} label={t("settings.showSummaries")} checked={shown}
        testId="show-summaries" onChange={setSummariesShown} />
      <SettingsSwitchRow icon={<SettingsGlyph name="chip" />} label={t("settings.localSummaries")} detail={t("settings.summaryBrowser")}
        checked={enabled} testId="local-summaries" onChange={setBrowserSummaryEnabled} />
    </SettingsSection>
  );
}
