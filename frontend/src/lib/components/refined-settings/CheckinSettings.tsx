/**
 * Settings → Privacy → Check-ins (docs/specs/check-ins.md): on/off, the default audience of space
 * check-ins (People I've met, no notifications, until changed or first asked), notifications,
 * suggestions near saved spaces (location compared on this device only) and per-space
 * "Don't suggest here". Synced in the encrypted preferences. Apple: CheckinSettingsView.swift.
 */
import { useEffect } from "react";
import { backend } from "#lib/backend";
import { checkinState, loadCheckins, setCheckinSettings } from "#lib/checkin-state";
import type { CheckinAudience } from "#lib/checkins";
import { demo } from "#lib/demo";
import { t } from "#lib/i18n";
import { useStore } from "#lib/store";
import "../MessageRequestSettings.css";
import SettingsGlyph, { type SettingsGlyphName } from "../SettingsGlyph";
import { SettingsChoiceRows, SettingsSheetRow, SettingsSwitchRow } from "../SettingsRow";

const AUDIENCES: { value: CheckinAudience; label: "checkins.audienceNobody" | "checkins.audienceMet" | "checkins.audienceClose"; icon: SettingsGlyphName }[] = [
  { value: "nobody", label: "checkins.audienceNobody", icon: "lock" },
  { value: "met", label: "checkins.audienceMet", icon: "group" },
  { value: "close", label: "checkins.audienceClose", icon: "heart" },
];

export default function CheckinSettings() {
  useStore();
  const available = !!backend().checkins;
  useEffect(() => { if (available && !checkinState.loaded) void loadCheckins(); }, [available]);
  if (!available) return null;
  const settings = checkinState.settings;
  const saved = demo.spaces.filter((space) => space.saved && !space.dummy);
  const change = (next: Parameters<typeof setCheckinSettings>[0]) => void setCheckinSettings(next);
  const audience = AUDIENCES.find((option) => option.value === settings.audience);
  return (
    <SettingsSheetRow icon={<SettingsGlyph name="here" />} label={t("settings.psCheckins")} testId="checkins-row"
      value={!settings.enabled ? t("settings.psCheckinsOff") : settings.audience === "met" ? t("settings.psAudienceMetShort") : t(audience?.label ?? "checkins.audienceMet")}>
      {() => <div className="checkin-settings" role="group" aria-label={t("settings.checkinsTitle")} data-component="CheckinSettings">
        <div className="settings-rows" data-grouped="">
          <SettingsSwitchRow icon={<SettingsGlyph name="here" />} label={t("settings.checkinsEnabled")} detail={t("settings.psCheckinsDetail")}
            checked={settings.enabled} disabled={!checkinState.loaded} testId="checkins-enabled"
            onChange={(on) => change({ enabled: on })} />
        </div>
        <h3 className="settings-sheet-caption">{t("settings.checkinsAudience")}</h3>
        <div className="settings-rows" data-grouped="">
          <SettingsChoiceRows label={t("settings.checkinsAudience")} value={settings.audience} disabled={!settings.enabled}
            options={AUDIENCES.map((option) => ({ value: option.value, label: t(option.label), icon: <SettingsGlyph name={option.icon} /> }))}
            onChange={(value) => change({ audience: value, ...(value === "nobody" ? { notify: false } : {}) })} />
        </div>
        <div className="settings-rows" data-grouped="">
          <SettingsSwitchRow icon={<SettingsGlyph name="bell" />} label={t("settings.checkinsNotify")} detail={t("checkins.alsoNotifyHint")}
            checked={settings.notify} disabled={!settings.enabled || settings.audience === "nobody"}
            onChange={(on) => change({ notify: on })} />
          <SettingsSwitchRow icon={<SettingsGlyph name="here" />} label={t("settings.checkinsNearby")} detail={t("settings.psNearbyDetail")}
            checked={settings.nearby} disabled={!settings.enabled}
            onChange={(on) => change({ nearby: on })} />
        </div>
        {saved.length ? <>
          <h3 className="settings-sheet-caption">{t("settings.psMutedSpaces")}</h3>
          <div className="settings-rows" data-grouped="">
            {saved.map((space) => (
              <SettingsSwitchRow key={space.id} icon={<SettingsGlyph name="eyeOff" />} label={space.title} detail={t("settings.checkinsMuted")}
                checked={settings.muted.includes(space.id)} disabled={!settings.enabled}
                onChange={(on) => change({ muted: on ? [...settings.muted, space.id] : settings.muted.filter((id) => id !== space.id) })} />
            ))}
          </div>
        </> : <p className="note">{t("settings.checkinsNoSpaces")}</p>}
      </div>}
    </SettingsSheetRow>
  );
}
