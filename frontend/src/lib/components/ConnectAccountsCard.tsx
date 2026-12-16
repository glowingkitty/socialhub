/** The "Post once, share everywhere" card (lib/connect-accounts-card.ts). Native: ConnectAccountsCard.swift. */
import { useId } from "react";
import CrosspostPlatformIcon from "./CrosspostPlatformIcon";
import { CONNECT_CARD_SERVICES } from "#lib/connect-accounts-card";
import { serviceName } from "#lib/crosspost";
import { t, useLanguage } from "#lib/i18n";
import "./ConnectAccountsCard.css";

export default function ConnectAccountsCard({ onConnect, onDismiss }: { onConnect: () => void; onDismiss: () => void }) {
  const id = useId();
  useLanguage();
  return (
    <section className="connect-accounts-card" aria-labelledby={`${id}-title`} data-component="ConnectAccountsCard">
      <button type="button" className="connect-accounts-close" aria-label={t("common.close")} onClick={onDismiss}>
        <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><path d="M6 6l12 12M18 6 6 18" /></svg>
      </button>
      <h2 id={`${id}-title`}>{t("crosspost.connectCardTitle")}</h2>
      <p>{t("crosspost.connectCardBody")}</p>
      <ul aria-label={CONNECT_CARD_SERVICES.map(serviceName).join(", ")}>
        {CONNECT_CARD_SERVICES.map((service) => <li key={service}><CrosspostPlatformIcon service={service} /></li>)}
      </ul>
      <button type="button" className="button primary" onClick={onConnect}>
        <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"><path d="M13 4.5H6.5a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2V11M15 3.5h5.5V9M20.5 3.5 11 13" /></svg>
        {t("crosspost.connectCardButton")}
      </button>
    </section>
  );
}
