import { useState } from "react";
import { t } from "#lib/i18n";
import "./ContactDiscovery.css";

export interface ContactDiscoveryMatchProps {
  name: string;
  onConnect: () => Promise<void>;
}

export default function ContactDiscoveryMatch({ name, onConnect }: ContactDiscoveryMatchProps) {
  const [opening, setOpening] = useState(false);
  const [failed, setFailed] = useState(false);

  async function connect() {
    setOpening(true);
    setFailed(false);
    try {
      await onConnect();
    } catch {
      setFailed(true);
    } finally {
      setOpening(false);
    }
  }

  return (
    <section className="contact-discovery-match">
      <p role="status">{t("privacy.contactDiscoveryJoined", { name })}</p>
      <button type="button" className="button primary" disabled={opening} onClick={() => void connect()}>
        {t("privacy.contactDiscoveryConnect")}
      </button>
      {failed ? <p className="contact-discovery-note" role="alert">{t("privacy.contactDiscoveryConnectFailed")}</p> : null}
    </section>
  );
}
