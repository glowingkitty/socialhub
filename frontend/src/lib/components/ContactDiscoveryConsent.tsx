import { useId, useState } from "react";
import { t } from "#lib/i18n";
import "./ContactDiscovery.css";

export interface ContactDiscoveryConsentProps {
  initialEnabled: boolean;
  onChange: (enabled: boolean) => void | Promise<void>;
  disabled?: boolean;
}

export default function ContactDiscoveryConsent({ initialEnabled, onChange, disabled }: ContactDiscoveryConsentProps) {
  const hint = useId();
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
    <div className="contact-discovery-consent">
      <label className="contact-discovery-toggle">
        <input type="checkbox" checked={enabled} disabled={disabled || saving}
          aria-describedby={hint} onChange={(event) => void change(event.currentTarget.checked)} />
        <span>{t("privacy.contactDiscoveryToggle")}</span>
      </label>
      <p className="contact-discovery-note" id={hint}>{t("privacy.contactDiscoveryNote")}</p>
      {status ? <p className="contact-discovery-note" role="alert">{status}</p> : null}
    </div>
  );
}
