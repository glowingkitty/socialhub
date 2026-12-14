/**
 * Settings → Plan (docs/specs/subscriptions.md "Payments"): the current plan and how it stands,
 * the launch gift's Plus offer, a monthly/yearly toggle, the four tiers side by side with their
 * prices and limits, and what is left of this quota month. Choosing a paid plan opens Stripe
 * Checkout (subscribe) or Stripe's confirm page (switch); "Manage subscription" opens the Stripe
 * portal. Posting stays free on every tier. The Apple app shows the same page read-only
 * (`PlansView.swift`): no prices to buy and no buttons until Apple payments are decided.
 */
import { useEffect, useState } from "react";
import { t } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import {
  limitText, money, monthsFree, planName, PLAN_ORDER, statusLine,
  type BillingInterval, type BillingStatus, type CatalogPlan, type PaidPlan,
} from "#lib/billing";
import { QUOTA_NAMES, type PostQuota, type QuotaName } from "#lib/post-quota";
import "./PlansSettings.css";

export interface PlansNotice { kind: "ok" | "info" | "error"; text: string }
export interface PlansSettingsProps {
  /** null while loading. */
  status: BillingStatus | null;
  interval: BillingInterval;
  onInterval: (interval: BillingInterval) => void;
  /** The plan (or "portal") whose Stripe page is opening. */
  busy: PaidPlan | "portal" | null;
  notice: PlansNotice | null;
  onChoose: (plan: PaidPlan) => void;
  onManage: () => void;
  /** What is left this quota month (`post_quota`), when shown. */
  quota: PostQuota | null;
  showLeft: boolean;
  onToggleLeft: () => void;
}

const LIMIT_LABEL: Record<QuotaName, () => string> = {
  public_posts: () => t("settings.plansLimitPublicPosts"),
  public_media: () => t("settings.plansLimitPublicMedia"),
  private_posts: () => t("settings.plansLimitPrivatePosts"),
  private_media: () => t("settings.plansLimitPrivateMedia"),
  videos: () => t("settings.plansLimitVideos"),
  video_minutes: () => t("settings.plansLimitVideoMinutes"),
  upload_bytes: () => t("settings.plansLimitUploadBytes"),
};
const date = (iso: string) => formatDate(iso, { day: "numeric", month: "long", year: "numeric" });
const rank = (plan: string) => PLAN_ORDER.indexOf(plan as (typeof PLAN_ORDER)[number]);

function priceLines(plan: CatalogPlan, interval: BillingInterval, currency: string) {
  if (!plan.price.month) return { main: money(0, currency), sub: null };
  if (interval === "month") return { main: t("settings.plansPriceMonth", { price: money(plan.price.month, currency) }), sub: null };
  return {
    main: t("settings.plansPriceYear", { price: money(plan.price.year, currency) }),
    sub: t("settings.plansPriceYearPerMonth", { price: money(Math.round(plan.price.year / 12), currency) }),
  };
}

export default function PlansSettings({ status, interval, onInterval, busy, notice, onChoose, onManage, quota, showLeft, onToggleLeft }: PlansSettingsProps) {
  if (!status) return <p className="plans-note" role="status" data-component="PlansSettings">{t("settings.plansLoading")}</p>;
  const { catalog } = status;
  const sub = status.subscription?.entitled ? status.subscription : null;
  const line = statusLine(status, date);
  const yearlyFree = monthsFree(catalog.plans.find(({ id }) => id === "plus")?.price ?? { month: 0, year: 0 });
  const plus = catalog.plans.find(({ id }) => id === "plus");
  return (
    <section className="plans" aria-labelledby="plans-current" data-component="PlansSettings">
      <div className="plans-current" data-plan={status.plan} data-component="PlansSettings">
        <h3 id="plans-current" data-component="PlansSettings">{t("settings.plansCurrent", { plan: planName(status.plan) })}</h3>
        {line ? <p className={sub?.status === "past_due" ? "plans-warning" : "plans-note"} data-component="PlansSettings">{line}</p> : null}
        {status.manage ? (
          <button type="button" className="button outline" onClick={onManage} disabled={busy !== null} aria-busy={busy === "portal" || undefined} data-plans-manage data-component="PlansSettings">
            {busy === "portal" ? t("settings.plansOpening") : t("settings.plansManage")}
          </button>
        ) : null}
        {status.manage ? <p className="plans-note" data-component="PlansSettings">{t("settings.plansManageNote")}</p> : null}
      </div>

      {notice ? <p className={`plans-notice ${notice.kind}`} role={notice.kind === "error" ? "alert" : "status"} data-component="PlansSettings">{notice.text}</p> : null}

      {status.offer && plus ? (
        <div className="plans-offer" data-plans-offer data-component="PlansSettings">
          <h4 data-component="PlansSettings">{t("settings.plansOfferTitle")}</h4>
          <p data-component="PlansSettings">{t("settings.plansOfferBody", { price: money(plus.price.month, catalog.currency) })}</p>
          {catalog.available ? (
            <button type="button" className="button primary" disabled={busy !== null} onClick={() => { onInterval("month"); onChoose("plus"); }} data-component="PlansSettings">
              {busy === "plus" ? t("settings.plansOpening") : t("settings.plansOfferButton")}
            </button>
          ) : null}
        </div>
      ) : null}

      <div className="plans-toggle" role="radiogroup" aria-label={t("settings.plansBilling")} data-component="PlansSettings">
        {(["month", "year"] as const).map((value) => (
          <button key={value} type="button" role="radio" aria-checked={interval === value} className="button outline" data-interval={value}
            onClick={() => onInterval(value)} data-component="PlansSettings">
            {value === "month" ? t("settings.plansMonthly") : t("settings.plansYearly")}
            {value === "year" && yearlyFree > 0 ? <small data-component="PlansSettings">{t("settings.plansMonthsFree", { count: yearlyFree })}</small> : null}
          </button>
        ))}
      </div>

      <h4 className="plans-heading" data-component="PlansSettings">{t("settings.plansCompare")}</h4>
      <ul className="plans-tiers" data-component="PlansSettings">
        {catalog.plans.map((plan) => {
          const price = priceLines(plan, interval, catalog.currency);
          const current = sub ? sub.plan === plan.id && sub.interval === interval : status.own_plan === plan.id && plan.id === "free";
          const inForce = status.plan === plan.id;
          const paid = plan.id !== "free";
          let action: string | null = null;
          if (paid && !current) action = sub ? t("settings.plansSwitch", { plan: planName(plan.id) }) : t("settings.plansChoose", { plan: planName(plan.id) });
          return (
            <li key={plan.id} className="plans-tier" data-tier={plan.id} data-current={inForce || undefined} data-component="PlansSettings">
              <div className="plans-tier-head" data-component="PlansSettings">
                <strong data-component="PlansSettings">{planName(plan.id)}</strong>
                {inForce ? <span className="plans-badge" data-component="PlansSettings">{t("settings.plansYourPlan")}</span> : null}
              </div>
              <p className="plans-price" data-component="PlansSettings">{price.main}{price.sub ? <small data-component="PlansSettings">{price.sub}</small> : null}</p>
              <dl className="plans-limits" data-component="PlansSettings">
                {QUOTA_NAMES.map((name) => (
                  <div key={name} data-component="PlansSettings">
                    <dt data-component="PlansSettings">{LIMIT_LABEL[name]()}</dt>
                    <dd data-component="PlansSettings">{limitText(plan.limits[name], name === "upload_bytes" ? "gib" : "count")}</dd>
                  </div>
                ))}
              </dl>
              {action && catalog.available && paid ? (
                <button type="button" className={rank(plan.id) > rank(status.plan) ? "button primary" : "button outline"} disabled={busy !== null}
                  aria-busy={busy === plan.id || undefined} onClick={() => onChoose(plan.id as PaidPlan)} data-choose={plan.id} data-component="PlansSettings">
                  {busy === plan.id ? t("settings.plansOpening") : action}
                </button>
              ) : null}
            </li>
          );
        })}
      </ul>

      {!catalog.available ? <p className="plans-note" role="status" data-component="PlansSettings">{t("settings.plansUnavailable")}</p> : null}
      <p className="plans-note" data-component="PlansSettings">{t("settings.plansPostingFree")}</p>
      <p className="plans-note" data-component="PlansSettings">{t("settings.plansVatNote")}</p>

      <button type="button" className="button outline plans-left-toggle" aria-expanded={showLeft} onClick={onToggleLeft} data-plans-left data-component="PlansSettings">
        {showLeft ? t("settings.plansHideLeft") : t("settings.plansSeeLeft")}
      </button>
      {showLeft ? (
        <div className="plans-left" data-component="PlansSettings">
          <h4 data-component="PlansSettings">{t("settings.plansLeftTitle", { date: date(status.quota_month_ends_at) })}</h4>
          {!quota ? <p className="plans-note" role="status" data-component="PlansSettings">{t("settings.plansLoading")}</p> : (
            <dl className="plans-limits" data-component="PlansSettings">
              {QUOTA_NAMES.map((name) => {
                const month = quota.quotas[name]?.month;
                const gib = name === "upload_bytes";
                const n = (v: number) => (gib ? `${Math.round((v / 1024 ** 3) * 10) / 10} GB` : String(v)); // i18n-ignore: number with unit
                return (
                  <div key={name} data-component="PlansSettings">
                    <dt data-component="PlansSettings">{LIMIT_LABEL[name]()}</dt>
                    <dd data-component="PlansSettings">{month ? t("settings.plansLeftOf", { left: n(month.left), limit: n(month.limit) }) : t("settings.plansNoLimit")}</dd>
                  </div>
                );
              })}
            </dl>
          )}
        </div>
      ) : null}
    </section>
  );
}

/** The live page: loads the plan, handles the return from Stripe and opens its pages. */
export function PlansPage() {
  const api = backend().billing;
  const [status, setStatus] = useState<BillingStatus | null>(null);
  const [interval, setInterval] = useState<BillingInterval>("month");
  const [busy, setBusy] = useState<PaidPlan | "portal" | null>(null);
  const [notice, setNotice] = useState<PlansNotice | null>(null);
  const [quota, setQuota] = useState<PostQuota | null>(null);
  const [showLeft, setShowLeft] = useState(false);

  useEffect(() => {
    if (!api) return;
    let live = true;
    const url = new URL(window.location.href);
    const checkout = url.searchParams.get("checkout");
    const session = url.searchParams.get("session_id");
    const changed = url.searchParams.get("change") || url.searchParams.get("portal");
    for (const key of ["checkout", "session_id", "change", "portal"]) url.searchParams.delete(key);
    if (checkout || changed) window.history.replaceState(window.history.state, "", url);
    const load = checkout === "success" && session ? api.finish(session) : api.status();
    load.then((next) => {
      if (!live || !next) return;
      setStatus(next);
      if (next.subscription?.interval) setInterval(next.subscription.interval);
      if (checkout === "success") {
        setNotice(next.subscription?.entitled
          ? { kind: "ok", text: t("settings.plansCheckoutDone", { plan: planName(next.plan) }) }
          : { kind: "info", text: t("settings.plansCheckoutPending") });
      } else if (checkout === "cancel") setNotice({ kind: "info", text: t("settings.plansCheckoutCancelled") });
      else if (changed) setNotice({ kind: "ok", text: t("settings.plansChangeDone") });
    }).catch((error: Error) => live && setNotice({ kind: "error", text: friendlyError(error, t("settings.plansError")) }));
    return () => { live = false; };
  }, [api]);

  useEffect(() => {
    if (!showLeft || quota) return;
    void backend().posts.quota?.().then((q) => setQuota(q ?? null)).catch(() => setQuota(null));
  }, [showLeft, quota]);

  if (!api) return null;
  const open = (which: PaidPlan | "portal", request: () => Promise<{ url: string }>) => {
    setBusy(which);
    setNotice(null);
    request()
      .then(({ url }) => window.location.assign(url))
      .catch((error: Error) => {
        setBusy(null);
        setNotice({ kind: "error", text: friendlyError(error, t("settings.plansError")) });
      });
  };
  return (
    <PlansSettings
      status={status}
      interval={interval}
      onInterval={setInterval}
      busy={busy}
      notice={notice}
      onChoose={(plan) => open(plan, () => api.checkout(plan, status?.offer && plan === "plus" ? "month" : interval))}
      onManage={() => open("portal", () => api.portal())}
      quota={quota}
      showLeft={showLeft}
      onToggleLeft={() => setShowLeft((v) => !v)}
    />
  );
}
