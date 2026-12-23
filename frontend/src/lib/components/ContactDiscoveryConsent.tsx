import { useState } from "react";
import { t } from "#lib/i18n";
import "./ContactDiscovery.css";
import SettingsGlyph from "./SettingsGlyph";
import { SettingsStatus, SettingsSwitchRow } from "./SettingsRow";

export interface ContactDiscoveryConsentProps {
  initialEnabled: boolean;
  onChange: (enabled: boolean) => void | Promise<void>;
  disabled?: boolean;
}

export default function ContactDiscoveryConsent({ initialEnabled, onChange, disabled }: ContactDiscoveryConsentProps) {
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

  return (
    <>
      <SettingsSwitchRow icon={<SettingsGlyph name="findMe" />} label={t("settings.psFindMe")}
        checked={enabled} disabled={disabled || saving} testId="contact-discovery" onChange={(next) => void change(next)} />
      <SettingsStatus alert={!!status}>{status}</SettingsStatus>
    </>
  );
}
