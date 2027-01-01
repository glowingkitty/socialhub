/**
 * The upgrade sheet (docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026", section 7
 * "Clients"): opens in context when a Free account tries to publish (a root post, an event, a
 * project, a community) instead of the creation flow, or when the server refuses with 402
 * `plan_required`. Publishing is part of every plan (owner correction, 14 Dec 2026: never "needs
 * Plus"): the sheet says what every plan includes and why it costs money, lets the person choose
 * Plus (recommended, pre-selected), Pro or Max by their needs with each plan's key limits, monthly
 * or yearly; Continue opens Stripe Checkout for the chosen plan. The horizon variant (402
 * `plan_horizon`) offers Pro (pre-selected) and Max. Native: `UpgradeSheet.swift`.
 */
import { useEffect, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { horizonMonths, money, monthsFree, planName, type BillingCatalog, type BillingInterval, type PaidPlan } from "#lib/billing";
import { billingState, closeUpgrade, refreshBilling, useBilling, type UpgradeReason, type UpgradeRequest } from "#lib/upgrade";
import { useStore } from "#lib/store";
import { signupPhotos } from "#lib/signup-steps";
import ActionIcon, { type ActionIconName } from "./ActionIcon";
import BottomSheet from "./BottomSheet";
import PlanWelcomeSheet from "./PlanWelcomeSheet";
import "./UpgradeSheet.css";

export interface UpgradeSheetProps {
  request: UpgradeRequest;
  /** The tier catalog; null while it loads. */
  catalog: BillingCatalog | null;
  interval: BillingInterval;
  onInterval: (interval: BillingInterval) => void;
  /** The chosen plan (starts at `offeredPlan(request)`). */
  plan: PaidPlan;
  onPlan: (plan: PaidPlan) => void;
  /** Stripe Checkout is opening. */
  busy: boolean;
  error: string | null;
  onContinue: () => void;
  onClose: () => void;
}

const REASON_TITLE: Record<UpgradeReason, () => string> = {
  post: () => t("billing.upgradeReasonPost"),
  event: () => t("billing.upgradeReasonEvent"),
  project: () => t("billing.upgradeReasonProject"),
  community: () => t("billing.upgradeReasonCommunity"),
  message: () => t("billing.upgradeReasonMessage"),
};

/** The pre-selected plan: Plus (recommended) to publish, Pro to plan events further ahead. */
export function offeredPlan(request: UpgradeRequest): PaidPlan {
  return request.kind === "horizon" ? "pro" : "plus";
}

/** The plans to choose from: all three, or Pro and Max when only a longer horizon helps. */
export function choices(request: UpgradeRequest): PaidPlan[] {
  return request.kind === "horizon" ? ["pro", "max"] : ["plus", "pro", "max"];
}

const PLAN_FOR: Record<PaidPlan, () => string> = {
  plus: () => t("billing.planForPlus"),
  pro: () => t("billing.planForPro"),
  max: () => t("billing.planForMax"),
};
const PLAN_ICON: Record<PaidPlan, ActionIconName> = { plus: "edit", pro: "video", max: "group" };

export default function UpgradeSheet({ request, catalog, interval, onInterval, plan: chosen, onPlan, busy, error, onContinue, onClose }: UpgradeSheetProps) {
  useLanguage();
  const plans = choices(request).flatMap((id) => catalog?.plans.find((p) => p.id === id) ?? []);
  const plan = plans.find(({ id }) => id === chosen) ?? plans[0];
  const title = request.kind === "horizon" ? t("billing.horizonTitle") : request.reason ? REASON_TITLE[request.reason]() : t("billing.upgradeTitle");
  const saving = plan ? monthsFree(plan.price) : 0;
  const ready = !!plan && !!catalog?.available;
  const price = (p: (typeof plans)[number]) => interval === "month"
    ? t("billing.priceMonth", { price: money(p.price.month, catalog!.currency) })
    : t("billing.priceYear", { price: money(p.price.year, catalog!.currency) });
  return (
    <BottomSheet className="upgrade-sheet" heading={title} onClose={() => { if (!busy) onClose(); }} closeDisabled={busy}
      data-component="UpgradeSheet" data-upgrade={request.kind === "horizon" ? "horizon" : request.reason ?? "plan"}
      footer={<>
        {error ? <p className="upgrade-error" role="alert">{error}</p> : null}
        {catalog && !catalog.available ? <p className="upgrade-note" role="status">{t("settings.plansUnavailable")}</p> : null}
        <button type="button" className="button primary upgrade-continue" disabled={!ready || busy} aria-busy={busy || undefined} onClick={onContinue}>
          <ActionIcon name="continue" size={18} />
          <span>{busy ? t("settings.plansOpening") : plan ? t("billing.upgradeContinuePlan", { plan: planName(plan.id) }) : t("billing.upgradeContinue")}</span>
        </button>
      </>}>
      {request.kind === "horizon" ? (
        request.days ? <p className="upgrade-lead">{t("billing.horizonBody", { days: request.days })}</p> : null
      ) : <>
        <p className="upgrade-lead">{request.reason === "message" ? t("billing.upgradeMessageLead") : t("billing.upgradeLead")}</p>
        <p className="upgrade-every"><span className="upgrade-glyph"><ActionIcon name="calendar" /></span>{t("billing.upgradeEveryPlan")}</p>
      </>}
      {plans.length ? <>
        <div className="upgrade-intervals" role="radiogroup" aria-label={t("settings.plansBilling")}>
          {(["month", "year"] as const).map((value) => (
            <button key={value} type="button" role="radio" aria-checked={interval === value} className="upgrade-interval" data-interval={value}
              onClick={() => onInterval(value)}>
              <span className="upgrade-glyph"><ActionIcon name={value === "month" ? "calendar" : "calendar-year"} /></span>
              <strong>{value === "month" ? t("billing.intervalMonth") : t("billing.intervalYear")}</strong>
              {value === "year" && saving > 0 ? <small className="upgrade-saving">{t("billing.yearlySaving")}</small> : null}
            </button>
          ))}
        </div>
        <div className="upgrade-plans" role="radiogroup" aria-label={t("billing.upgradeChoose")}>
          {plans.map((p) => {
            const months = horizonMonths(p);
            return (
              <button key={p.id} type="button" role="radio" aria-checked={p.id === plan?.id} className="upgrade-plan" data-plan={p.id}
                onClick={() => onPlan(p.id as PaidPlan)}>
                <span className="upgrade-glyph"><ActionIcon name={PLAN_ICON[p.id as PaidPlan]} /></span>
                <span className="upgrade-plan-text">
                  <span className="upgrade-plan-head">
                    <strong>{planName(p.id)}</strong>
                    {p.id === "plus" ? <small className="upgrade-recommended">{t("billing.planRecommended")}</small> : null}
                    <span className="upgrade-plan-price">{price(p)}</span>
                  </span>
                  <span className="upgrade-plan-for">{PLAN_FOR[p.id as PaidPlan]()}</span>
                  <span className="upgrade-plan-limits">{t("billing.planKeyLimitsUnits", {
                    posts: formatNumber(p.limits.posts?.day ?? 0), photos: formatNumber(p.limits.public_media.month ?? 0),
                    units: formatNumber(catalog?.units?.video ?? 5),
                  })}</span>
                  {months ? <span className="upgrade-plan-limits">{t("billing.planKeyEvents", { months })}</span> : null}
                </span>
              </button>
            );
          })}
        </div>
      </> : !catalog ? <p className="upgrade-note" role="status">{t("settings.plansLoading")}</p> : null}
      {request.kind === "horizon" ? null : <>
        <section className="upgrade-why" aria-labelledby="upgrade-why-title">
          <h3 id="upgrade-why-title"><span className="upgrade-glyph"><ActionIcon name="shield" /></span>{t("billing.upgradeWhyTitle")}</h3>
          <p>{t("billing.upgradeWhy")}</p>
        </section>
        <p className="upgrade-free"><span className="upgrade-glyph"><ActionIcon name="chat" /></span>{t("billing.upgradeFreeStays")}</p>
      </>}
    </BottomSheet>
  );
}

/** The sheet for one request: loads the catalog when needed and opens Stripe Checkout. */
export function LiveUpgradeSheet({ request, onClose }: { request: UpgradeRequest; onClose: () => void }) {
  const status = useBilling();
  const [interval, setInterval] = useState<BillingInterval>("month");
  const [plan, setPlan] = useState<PaidPlan>(offeredPlan(request));
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => { if (!billingState.status) void refreshBilling(); }, []);
  const api = backend().billing;
  return <UpgradeSheet request={request} catalog={status?.catalog ?? null} interval={interval} onInterval={setInterval}
    plan={plan} onPlan={setPlan}
    busy={busy} error={error} onClose={onClose}
    onContinue={() => {
      if (!api) return;
      setBusy(true);
      setError(null);
      api.checkout(plan, interval)
        .then(({ url }) => window.location.assign(url))
        .catch((failure: Error) => {
          setBusy(false);
          setError(friendlyError(failure, t("settings.plansError")));
        });
    }} />;
}

/**
 * Mounted once in the app shell: loads the billing status while signed in, shows the upgrade
 * sheet for a request from anywhere in the app, and the launch promo's one-time welcome note.
 */
export function UpgradeHost({ account, onSeePlans }: { account: string | null; onSeePlans: () => void }) {
  useStore();
  const [welcomed, setWelcomed] = useState(false);
  useEffect(() => { void refreshBilling(); }, [account]);
  const status = billingState.status;
  const request = billingState.request;
  if (request) return <LiveUpgradeSheet key={request.kind} request={request} onClose={closeUpgrade} />;
  if (status?.welcome && status.promo_until && !welcomed && !signupPhotos.step) {
    const plus = status.catalog.plans.find(({ id }) => id === "plus");
    const acknowledge = () => {
      setWelcomed(true);
      void backend().billing?.welcomeSeen().catch(() => {});
      if (billingState.status) billingState.status = { ...billingState.status, welcome: false };
    };
    return <PlanWelcomeSheet until={status.promo_until} price={plus?.price} currency={status.catalog.currency}
      onOk={acknowledge} onSeePlans={() => { acknowledge(); onSeePlans(); }} />;
  }
  return null;
}
