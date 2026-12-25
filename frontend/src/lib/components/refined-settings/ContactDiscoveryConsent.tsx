import { useState } from "react";
import { t } from "#lib/i18n";
import "../ContactDiscovery.css";
import SettingsGlyph from "../SettingsGlyph";
import { SettingsSheetRow, SettingsStatus, SettingsSwitchRow } from "../SettingsRow";

export interface ContactDiscoveryConsentProps {
  initialEnabled: boolean;
  onChange: (enabled: boolean) => void | Promise<void>;
  disabled?: boolean;
  /** Outside Settings (sign-up): a card of its own with the explanation behind "Learn more". */
  explain?: boolean;
}

export default function ContactDiscoveryConsent({ initialEnabled, onChange, disabled, explain }: ContactDiscoveryConsentProps) {
  const [enabled, setEnabled] = useState(initialEnabled);
  const [saving, setSaving] = useState(false);
  const [status, setStatus] = useState("");

  async function change(next: boolean) {
    setEnabled(next);
    setStatus("");
    setSaving(true);
    try {
      await onChange(next);
    } catch {
      setEnabled(!next);
      setStatus(t("privacy.saveSettingFailed"));
    } finally {
      setSaving(false);
    }
  }

  const row = (
    <>
      <SettingsSwitchRow icon={<SettingsGlyph name="findMe" />} label={t("settings.psFindMe")}
        checked={enabled} disabled={disabled || saving} testId="contact-discovery" onChange={(next) => void change(next)} />
      <SettingsStatus alert={!!status}>{status}</SettingsStatus>
    </>
  );
  if (!explain) return row;
  return <div className="settings-rows" data-grouped>
    {row}
    <SettingsSheetRow icon={<SettingsGlyph name="info" />} label={t("settings.moreAbout")} heading={t("settings.psFindMe")} testId="contact-discovery-more">
      {() => <p>{t("privacy.contactDiscoveryNote")}</p>}
    </SettingsSheetRow>
  </div>;
}
