// One switch, as in the apps (Marco, 16 Dec 2026; SummaryModelSettingsView.swift). The browser's
// model is the only one the web has; it is shown as information, not chosen.
import { t } from "#lib/i18n";
import "./SummaryModelSettings.css";
import { setBrowserSummaryEnabled, setSummariesShown, useBrowserSummaryEnabled, useSummariesShown } from "#lib/summaries";

export default function SummaryModelSettings() {
  const enabled = useBrowserSummaryEnabled();
  const shown = useSummariesShown();
  return (
    <div className="sc-appshell summary-settings">
      <label className="toggle-row">
        <input type="checkbox" role="switch" checked={shown} onChange={(event) => setSummariesShown(event.currentTarget.checked)} />
        <span>{t("settings.showSummaries")}</span>
      </label>
      <label className="toggle-row">
        <input type="checkbox" role="switch" checked={enabled} onChange={(event) => setBrowserSummaryEnabled(event.currentTarget.checked)} />
        <span>{t("settings.localSummaries")}</span>
      </label>
      <p className="sc-appshell">{t("settings.summaryBrowser")}</p>
    </div>
  );
}
