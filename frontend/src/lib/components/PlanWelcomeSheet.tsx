/**
 * The launch promo's welcome note (docs/specs/subscriptions.md section 5): shown once, on the
 * first device that opens the app after the account got Plus free for a month. "Got it" records
 * it (`POST /me/billing/welcome-seen`). Native: `PlanWelcomeSheet.swift`.
 */
import { t, useLanguage } from "#lib/i18n";
import ActionIcon from "./ActionIcon";
import BottomSheet from "./BottomSheet";
import "./UpgradeSheet.css";

export interface PlanWelcomeSheetProps {
  /** Plus's monthly price after the free month, formatted ("€3"). */
  price: string;
  onOk: () => void;
}

export default function PlanWelcomeSheet({ price, onOk }: PlanWelcomeSheetProps) {
  useLanguage();
  return (
    <BottomSheet className="upgrade-sheet plan-welcome-sheet" heading={t("billing.welcomeTitle")} onClose={onOk} data-component="PlanWelcomeSheet"
      footer={<button type="button" className="button primary upgrade-continue" onClick={onOk}>
        <ActionIcon name="select" size={18} /><span>{t("billing.welcomeOk")}</span>
      </button>}>
      <p className="upgrade-lead">{t("billing.welcomeBody", { price })}</p>
      <p className="upgrade-free"><span className="upgrade-glyph"><ActionIcon name="paid" /></span>{t("billing.welcomeNoCharge")}</p>
    </BottomSheet>
  );
}
