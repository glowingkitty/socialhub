/**
 * The upgrade sheet (docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026", section 7
 * "Clients"): opens in context when a Free account tries to publish (a root post, an event, a
 * project, a community) instead of the creation flow, or when the server refuses with 402
 * `plan_required`. It says what Plus includes (from the catalog), why it costs money, what stays
 * free, and offers Plus monthly or yearly; Continue opens Stripe Checkout. The horizon variant
 * (402 `plan_horizon`) offers Pro for planning events further ahead. Native: `UpgradeSheet.swift`.
 */
import { useEffect, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { money, monthsFree, type BillingCatalog, type BillingInterval, type PaidPlan } from "#lib/billing";
import { billingState, closeUpgrade, refreshBilling, useBilling, type UpgradeReason, type UpgradeRequest } from "#lib/upgrade";
import { useStore } from "#lib/store";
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
};

/** The plan the sheet offers: Plus to publish, Pro to plan events further ahead. */
export function offeredPlan(request: UpgradeRequest): PaidPlan {
  return request.kind === "horizon" ? "pro" : "plus";
}

export default function UpgradeSheet({ request, catalog, interval, onInterval, busy, error, onContinue, onClose }: UpgradeSheetProps) {
  useLanguage();
  const planId = offeredPlan(request);
  const plan = catalog?.plans.find(({ id }) => id === planId);
  const title = request.kind === "horizon" ? t("billing.horizonTitle") : request.reason ? REASON_TITLE[request.reason]() : t("billing.upgradeTitle");
  const includes: [ActionIconName, string][] = plan && request.kind === "plan" ? [
    ["photo", t("billing.upgradeIncludesPosts", { posts: plan.limits.public_posts.month ?? 0, photos: plan.limits.public_media.month ?? 0 })],
    ["video", t("billing.upgradeIncludesVideos", { videos: plan.limits.videos.month ?? 0 })],
    ["calendar", t("billing.upgradeIncludesEvents")],
    ["group", t("billing.upgradeIncludesCommunities")],
  ] : [];
  const saving = plan ? monthsFree(plan.price) : 0;
  const ready = !!plan && !!catalog?.available;
  return (
    <BottomSheet className="upgrade-sheet" heading={title} onClose={() => { if (!busy) onClose(); }} closeDisabled={busy}
      data-component="UpgradeSheet" data-upgrade={request.kind === "horizon" ? "horizon" : request.reason ?? "plan"}
      footer={<>
        {error ? <p className="upgrade-error" role="alert">{error}</p> : null}
        {catalog && !catalog.available ? <p className="upgrade-note" role="status">{t("settings.plansUnavailable")}</p> : null}
        <button type="button" className="button primary upgrade-continue" disabled={!ready || busy} aria-busy={busy || undefined} onClick={onContinue}>
          <ActionIcon name="continue" size={18} />
          <span>{busy ? t("settings.plansOpening") : t("billing.upgradeContinue")}</span>
        </button>
      </>}>
      {request.kind === "horizon" ? (
        request.days ? <p className="upgrade-lead">{t("billing.horizonBody", { days: request.days })}</p> : null
      ) : <>
        <p className="upgrade-lead">{t("billing.upgradeLead")}</p>
        {includes.length ? <ul className="upgrade-includes" aria-label={t("billing.upgradeTitle")}>
          {includes.map(([icon, text]) => <li key={icon}><span className="upgrade-glyph"><ActionIcon name={icon} /></span>{text}</li>)}
        </ul> : !catalog ? <p className="upgrade-note" role="status">{t("settings.plansLoading")}</p> : null}
        <section className="upgrade-why" aria-labelledby="upgrade-why-title">
          <h3 id="upgrade-why-title"><span className="upgrade-glyph"><ActionIcon name="shield" /></span>{t("billing.upgradeWhyTitle")}</h3>
          <p>{t("billing.upgradeWhy")}</p>
        </section>
        <p className="upgrade-free"><span className="upgrade-glyph"><ActionIcon name="chat" /></span>{t("billing.upgradeFreeStays")}</p>
      </>}
      {plan ? (
        <div className="upgrade-intervals" role="radiogroup" aria-label={t("settings.plansBilling")}>
          {(["month", "year"] as const).map((value) => (
            <button key={value} type="button" role="radio" aria-checked={interval === value} className="upgrade-interval" data-interval={value}
              onClick={() => onInterval(value)}>
              <span className="upgrade-glyph"><ActionIcon name={value === "month" ? "calendar" : "calendar-year"} /></span>
              <span className="upgrade-interval-text">
                <strong>{value === "month" ? t("billing.intervalMonth") : t("billing.intervalYear")}</strong>
                <span>{value === "month"
                  ? t("billing.priceMonth", { price: money(plan.price.month, catalog!.currency) })
                  : t("billing.priceYear", { price: money(plan.price.year, catalog!.currency) })}</span>
              </span>
              {value === "year" && saving > 0 ? <small className="upgrade-saving">{t("billing.yearlySaving")}</small> : null}
            </button>
          ))}
        </div>
      ) : null}
    </BottomSheet>
  );
}

/** The sheet for one request: loads the catalog when needed and opens Stripe Checkout. */
export function LiveUpgradeSheet({ request, onClose }: { request: UpgradeRequest; onClose: () => void }) {
  const status = useBilling();
  const [interval, setInterval] = useState<BillingInterval>("month");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => { if (!billingState.status) void refreshBilling(); }, []);
  const api = backend().billing;
  return <UpgradeSheet request={request} catalog={status?.catalog ?? null} interval={interval} onInterval={setInterval}
    busy={busy} error={error} onClose={onClose}
    onContinue={() => {
      if (!api) return;
      setBusy(true);
      setError(null);
      api.checkout(offeredPlan(request), interval)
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
export function UpgradeHost({ account }: { account: string | null }) {
  useStore();
  const [welcomed, setWelcomed] = useState(false);
  useEffect(() => { void refreshBilling(); }, [account]);
  const status = billingState.status;
  const request = billingState.request;
  if (request) return <LiveUpgradeSheet key={request.kind} request={request} onClose={closeUpgrade} />;
  if (status?.welcome && !welcomed) {
    const plus = status.catalog.plans.find(({ id }) => id === "plus");
    return <PlanWelcomeSheet price={money(plus?.price.month ?? 0, status.catalog.currency)} onOk={() => {
      setWelcomed(true);
      void backend().billing?.welcomeSeen().catch(() => {});
      if (billingState.status) billingState.status = { ...billingState.status, welcome: false };
    }} />;
  }
  return null;
}
