import { useEffect, useState } from "react";
import { core } from "#lib/backend/real";
import { t } from "#lib/i18n";
import ContactDiscoveryConsent from "./ContactDiscoveryConsent";

type DiscoveryPreference = { enabled: boolean };

export default function ContactDiscoverySettings() {
  const [preference, setPreference] = useState<DiscoveryPreference>();
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let active = true;
    core<DiscoveryPreference>("contact_discovery_settings").then(
      (value) => { if (active) setPreference(value); },
      () => { if (active) setFailed(true); },
    );
    return () => { active = false; };
  }, []);

  if (failed) return <p className="contact-discovery-note" role="alert">{t("privacy.loadSettingFailed")}</p>;
  if (!preference) return <ContactDiscoveryConsent initialEnabled={false} disabled onChange={() => {}} />;
  return <ContactDiscoveryConsent key="loaded" initialEnabled={preference.enabled} onChange={async (enabled) => {
    await core("contact_discovery_set", { enabled });
  }} />;
}
