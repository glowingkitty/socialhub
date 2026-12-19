import { useEffect } from "react";
import { filterPanelId, floating } from "#lib/floating";
import { setTip } from "#lib/people-discovery";
import { t } from "#lib/i18n";
import "./PeopleFilterTip.css";

/**
 * The one-time tip above the round filter button (bottom left): "Tap here to find people who share
 * your interests". Shown once per account (people-discovery.ts decides when); dismissed with the
 * button, Escape, or by opening the filters (then it has done its job).
 */
export default function PeopleFilterTip() {
  const opened = !!floating.filters[filterPanelId("people")]?.open;
  useEffect(() => {
    if (opened) setTip("dismissed");
  }, [opened]);
  useEffect(() => {
    const onKey = (event: KeyboardEvent) => { if (event.key === "Escape") setTip("dismissed"); };
    addEventListener("keydown", onKey);
    return () => removeEventListener("keydown", onKey);
  }, []);
  return (
    <div className="people-filter-tip" role="status" data-component="PeopleFilterTip">
      <p>{t("people.filterTip")}</p>
      <button type="button" onClick={() => setTip("dismissed")}>{t("people.filterTipDismiss")}</button>
    </div>
  );
}
