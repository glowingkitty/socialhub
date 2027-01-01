/**
 * Guest against Plus (boards PhOvL and MacOvL). A wide page shows
 * both plans side by side; a narrow one has a Guest | Plus switch, Plus first. Behind `GUEST_PLUS`.
 * Native: PlansOverviewView.swift.
 */
import { useId, useState, type ReactNode } from "react";
import { t, useLanguage } from "#lib/i18n";
import { money } from "#lib/billing";
import { moreNumbers, planNumbers, type FileDeletion } from "#lib/guest-plus";
import Lucide from "./Lucide";
import { BackupArt, ChatArt, DeviceArt, EverywhereArt, RequestArt, ScanArt, SyncArt, TogetherArt } from "./PlansOverviewArt";
import "./PlansOverview.css";

export interface PlansOverviewProps {
  /** Gross Plus prices in cents. */
  price: { month: number; year: number };
  currency: string;
  fileDeletion: FileDeletion;
  /** Sign-up or payment is opening. */
  busy: boolean;
  error: string | null;
  /** Left out where the page around it already has a way back. */
  onBack?: () => void;
  onGuest: () => void;
  onPlus: () => void;
}

type Shown = "guest" | "plus";

function Card({ art, title, body, wide = false }: { art: ReactNode; title: string; body: string; wide?: boolean }) {
  return <li className="po-card" data-wide={wide || undefined}>{art}<div><h3>{title}</h3><p>{body}</p></div></li>;
}

export default function PlansOverview({ price, currency, fileDeletion, busy, error, onBack, onGuest, onPlus }: PlansOverviewProps) {
  useLanguage();
  const id = useId();
  const [shown, setShown] = useState<Shown>("plus");
  const [all, setAll] = useState(false);
  const month = money(price.month, currency);
  const year = money(price.year, currency);
  const guestButton = <button type="button" className="po-main" data-kind="guest" onClick={onGuest}>{t("billing.guestContinue")}</button>;
  const plusButton = <button type="button" className="po-main" data-kind="plus" disabled={busy} aria-busy={busy || undefined} onClick={onPlus}>
    <Lucide name="sparkles" size={20} />{t("billing.plusSignUp")}
  </button>;
  return (
    <div className="plans-overview" data-shown={shown}>
      <div className="po-page">
        <header className="po-head">
          {onBack ? <button type="button" className="po-back" aria-label={t("common.back")} onClick={onBack}><Lucide name="chevron-left" size={24} /></button> : null}
          <h1>{t("billing.overviewTitle")}</h1>
          <p className="po-lead">{t("billing.overviewLead")}</p>
          <p className="po-lead-price">{shown === "plus" ? t("billing.overviewPrice", { month, year }) : t("billing.overviewLead")}</p>
        </header>
        <div className="po-switcher" role="radiogroup" aria-label={t("billing.overviewPlans")}>
          {(["guest", "plus"] as const).map((plan) => <button key={plan} type="button" role="radio" aria-checked={shown === plan} onClick={() => setShown(plan)}>
            {plan === "guest" ? t("billing.planGuest") : t("settings.planPlus")}
          </button>)}
        </div>
        <div className="po-plans">
          <section className="po-plan" data-plan="guest" aria-labelledby={`${id}-guest`}>
            <div className="po-plan-head"><h2 id={`${id}-guest`}>{t("billing.planGuest")}</h2><strong>{t("billing.overviewFree")}</strong><p>{t("billing.overviewGuestLead")}</p></div>
            <ul>
              <Card art={<ScanArt />} title={t("billing.cardScanTitle")} body={t("billing.cardScanBody")} />
              <Card art={<ChatArt />} title={t("billing.cardChatTitle")} body={t("billing.cardChatBody")} />
              <Card art={<DeviceArt />} title={t("billing.cardDeviceTitle")} body={t("billing.cardDeviceBody")} />
            </ul>
            {guestButton}
          </section>
          <section className="po-plan" data-plan="plus" aria-labelledby={`${id}-plus`}>
            <div className="po-plan-head"><h2 id={`${id}-plus`}>{t("settings.planPlus")}</h2><strong>{t("billing.priceMonth", { price: month })}</strong><p>{t("billing.overviewPlusLead")}</p><small>{t("billing.overviewOrYear", { price: year })}</small></div>
            <ul>
              <Card wide art={<SyncArt />} title={t("billing.cardSyncTitle")} body={t("billing.cardSyncBody")} />
              <Card art={<TogetherArt />} title={t("billing.cardTogetherTitle")} body={t("billing.cardTogetherBody")} />
              <Card art={<RequestArt />} title={t("billing.cardRequestTitle")} body={t("billing.cardRequestBody")} />
              <Card art={<BackupArt />} title={t("billing.cardBackupTitle")} body={t("billing.cardBackupBody")} />
              <Card art={<EverywhereArt />} title={t("billing.cardEverywhereTitle")} body={t("billing.cardEverywhereBody")} />
            </ul>
            <p className="po-no-ads">{t("billing.overviewNoAds")}</p>
            {plusButton}
          </section>
        </div>
        <section className="po-numbers" aria-labelledby={`${id}-numbers`}>
          <h2 id={`${id}-numbers`}>{t("billing.numbersTitle")}</h2>
          <table id={`${id}-table`}>
            <thead><tr><td /><th scope="col">{t("billing.planGuest")}</th><th scope="col">{t("settings.planPlus")}</th></tr></thead>
            <tbody>
              {planNumbers().map((row) => <tr key={row.id} data-number={row.id}>
                <th scope="row"><Lucide name={row.icon} size={20} />{row.label}</th>
                <td>{row.guest}<span className="po-bar"><i style={{ width: `${row.share * 100}%` }} /></span></td>
                <td>{row.plus}<span className="po-bar"><i style={{ width: "100%" }} /></span></td>
              </tr>)}
              {all ? moreNumbers().map((row) => <tr key={row.id} data-number={row.id} data-more="">
                <th scope="row"><Lucide name={row.icon} size={20} />{row.label}</th><td>{row.guest}</td><td>{row.plus}</td>
              </tr>) : null}
            </tbody>
          </table>
          <p className="po-note">{t("billing.numbersNotePhotos")}</p>
          <p className="po-note">{fileDeletion === "delivered" ? t("billing.numbersNoteFilesDelivered") : t("billing.numbersNoteFilesLimit")}</p>
        </section>
        <button type="button" className="po-main" data-kind="all" aria-expanded={all} aria-controls={`${id}-table`} onClick={() => setAll(!all)}>
          {all ? t("billing.compareLess") : t("billing.compareAll")}<Lucide name={all ? "chevron-up" : "chevron-down"} size={20} />
        </button>
        {error ? <p className="po-error" role="alert">{error}</p> : null}
      </div>
      <div className="po-dock">{shown === "plus" ? plusButton : guestButton}</div>
    </div>
  );
}
