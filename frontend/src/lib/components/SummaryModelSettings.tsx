import { t } from "#lib/i18n";
import { setBrowserSummaryEnabled, useBrowserSummaryEnabled } from "#lib/summaries";

export default function SummaryModelSettings() {
  const enabled = useBrowserSummaryEnabled();
  return (
    <label className="sc-appshell">
      <span>{t("settings.summaryModel")}</span>
      <select className="sc-appshell" value={enabled ? "browser" : "off"} onChange={(event) => setBrowserSummaryEnabled(event.currentTarget.value === "browser")}>
        <option value="off">{t("common.off")}</option>
        <option value="browser">{t("settings.summaryBrowser")}</option>
      </select>
    </label>
  );
}
