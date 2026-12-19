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
import "./MessageRequestSettings.css";

const AUDIENCES: { value: CheckinAudience; label: "checkins.audienceNobody" | "checkins.audienceMet" | "checkins.audienceClose" }[] = [
  { value: "nobody", label: "checkins.audienceNobody" },
  { value: "met", label: "checkins.audienceMet" },
  { value: "close", label: "checkins.audienceClose" },
];

export default function CheckinSettings() {
  useStore();
  const available = !!backend().checkins;
  useEffect(() => { if (available && !checkinState.loaded) void loadCheckins(); }, [available]);
  if (!available) return null;
  const settings = checkinState.settings;
  const saved = demo.spaces.filter((space) => space.saved && !space.dummy);
  const change = (next: Parameters<typeof setCheckinSettings>[0]) => void setCheckinSettings(next);
  return (
    <div className="message-request-settings" role="group" aria-labelledby="checkin-settings-title" data-component="CheckinSettings">
      <h3 id="checkin-settings-title">{t("settings.checkinsTitle")}</h3>
      <label className="toggle-row">
        <input type="checkbox" role="switch" checked={settings.enabled} disabled={!checkinState.loaded}
          onChange={(event) => change({ enabled: event.currentTarget.checked })} data-testid="checkins-enabled" />
        <span>{t("settings.checkinsEnabled")}</span>
      </label>
      <p className="note">{t("settings.checkinsEnabledHint")}</p>
      <fieldset className="checkin-settings-audience" disabled={!settings.enabled}>
        <legend>{t("settings.checkinsAudience")}</legend>
        {AUDIENCES.map((option) => (
          <label key={option.value} className="toggle-row">
            <input type="radio" name="checkin-default-audience" checked={settings.audience === option.value}
              onChange={() => change({ audience: option.value, ...(option.value === "nobody" ? { notify: false } : {}) })} />
            <span>{t(option.label)}</span>
          </label>
        ))}
      </fieldset>
      <label className="toggle-row">
        <input type="checkbox" role="switch" checked={settings.notify} disabled={!settings.enabled || settings.audience === "nobody"}
          onChange={(event) => change({ notify: event.currentTarget.checked })} />
        <span>{t("settings.checkinsNotify")}</span>
      </label>
      <p className="note">{t("checkins.alsoNotifyHint")}</p>
      <label className="toggle-row">
        <input type="checkbox" role="switch" checked={settings.nearby} disabled={!settings.enabled}
          onChange={(event) => change({ nearby: event.currentTarget.checked })} />
        <span>{t("settings.checkinsNearby")}</span>
      </label>
      <p className="note">{t("settings.checkinsNearbyHint")}</p>
      {saved.length ? <ul className="checkin-settings-spaces">
        {saved.map((space) => (
          <li key={space.id}>
            <label className="toggle-row">
              <input type="checkbox" role="switch" checked={settings.muted.includes(space.id)} disabled={!settings.enabled}
                onChange={(event) => change({ muted: event.currentTarget.checked
                  ? [...settings.muted, space.id] : settings.muted.filter((id) => id !== space.id) })} />
              <span>{space.title}: {t("settings.checkinsMuted")}</span>
            </label>
          </li>
        ))}
      </ul> : <p className="note">{t("settings.checkinsNoSpaces")}</p>}
    </div>
  );
}
