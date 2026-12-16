// One switch, as in the apps (Marco, 16 Dec 2026; SummaryModelSettingsView.swift). The browser's
// model is the only one the web has; it is shown as information, not chosen.
import { t } from "#lib/i18n";
import { setBrowserSummaryEnabled, useBrowserSummaryEnabled } from "#lib/summaries";

export default function SummaryModelSettings() {
  const enabled = useBrowserSummaryEnabled();
  return (
    <div className="sc-appshell">
      <label className="sc-appshell">
        <span>{t("settings.localSummaries")}</span>
        <input type="checkbox" role="switch" checked={enabled} onChange={(event) => setBrowserSummaryEnabled(event.currentTarget.checked)} />
      </label>
      <p className="sc-appshell">{t("settings.summaryBrowser")}</p>
    </div>
  );
}
