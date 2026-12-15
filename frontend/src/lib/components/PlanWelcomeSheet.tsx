import { money, type CatalogPlan } from "#lib/billing";
import { t, useLanguage } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";
import ActionIcon from "./ActionIcon";
import BottomSheet from "./BottomSheet";
import "./UpgradeSheet.css";

export interface PlanWelcomeSheetProps {
  until: string;
  price?: CatalogPlan["price"];
  currency?: string;
  onOk: () => void;
  onSeePlans: () => void;
}

const benefits = [
  ["audience", "billing.giftPost"],
  ["calendar", "billing.giftEvent"],
  ["group", "billing.giftCommunity"],
] as const;

export default function PlanWelcomeSheet({ until, price, currency, onOk, onSeePlans }: PlanWelcomeSheetProps) {
  useLanguage();
  const prices = price?.month && price.year && currency ? { ...price, currency } : { month: 300, year: 3000, currency: "EUR" };
  const monthly = money(prices.month, prices.currency);
  const yearly = money(prices.year, prices.currency);
  const date = formatDate(until, { day: "numeric", month: "short", year: "numeric" });
  return (
    <BottomSheet className="upgrade-sheet plan-welcome-sheet" heading={t("billing.giftHeadline")} onClose={onOk} data-component="PlanWelcomeSheet"
      footer={<div className="plan-welcome-actions">
        <button type="button" className="button primary upgrade-continue" onClick={onOk}>{t("billing.welcomeOk")}</button>
        <button type="button" className="button outline upgrade-continue" onClick={onSeePlans}>{t("billing.giftSeePlans")}</button>
      </div>}>
      <p className="upgrade-lead">{t("billing.welcomeTitle")}</p>
      <ul className="plan-welcome-benefits">
        {benefits.map(([icon, label]) => <li key={icon}><span className="upgrade-glyph"><ActionIcon name={icon} size={19} /></span>{t(label)}</li>)}
      </ul>
      <div className="plan-welcome-timeline">
        <strong>{t("billing.giftFreeUntil", { date })}</strong>
        <span>{t("billing.giftAfter", { monthly, yearly })}</span>
      </div>
      <p className="upgrade-free"><span className="upgrade-glyph"><ActionIcon name="shield" /></span>{t("billing.giftNoCard")}</p>
    </BottomSheet>
  );
}
