/**
 * Settings → Billing (docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026", "Payments"):
 * the current plan and how it stands, the launch promo's last-week note, the launch gift's Plus
 * offer, what this month used against the plan's limits, a monthly/yearly toggle and the four
 * tiers with their prices and limits. Free accounts chat, read and join; publishing needs Plus.
 * Choosing a paid plan opens Stripe Checkout (subscribe) or Stripe's confirm page (switch);
 * "Manage subscription" opens the Stripe portal. A plan bought in the App Store is managed there:
 * no buttons to buy here, a link to Apple's subscriptions page instead. Native: `PlansView.swift`.
 */
import { useEffect, useRef, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import { formatDate, formatNumber } from "#lib/i18n/format";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import {
  APP_STORE_SUBSCRIPTIONS, horizonMonths, limitText, money, monthsFree, planName, PLAN_ORDER, statusLine, storageCap,
  type BillingInterval, type BillingStatus, type CatalogPlan, type PaidPlan, type UsageName,
  billingReturnPending, takeBillingReturn,
} from "#lib/billing";
import { formatBytes, QUOTA_NAMES, type PostQuota, type QuotaPeriod } from "#lib/post-quota";
import { billingState, useBilling } from "#lib/upgrade";
import { openAccountSheet } from "#lib/backend/account-sheet";
import { FILE_DELETION, GUEST_PLUS } from "#lib/guest-plus";
import { startPlusSignup } from "#lib/plus-signup";
import ActionIcon, { type ActionIconName } from "./ActionIcon";
import PlansOverview, { type PlansOverviewProps } from "./PlansOverview";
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
  onChoose: (plan: PaidPlan, interval?: BillingInterval) => void;
  onManage: () => void;
  /** This quota month's usage (`post_quota`); null while it loads or without an account. */
  quota: PostQuota | null;
  quotaLoading?: boolean;
  onRetry: () => void;
}

const LIMIT_LABEL: Record<UsageName, () => string> = {
  posts: () => t("settings.plansLimitPosts"),
  public_posts: () => t("settings.plansLimitPublicReplies"),
  public_media: () => t("settings.plansLimitPublicUnits"),
  private_posts: () => t("settings.plansLimitPrivateReplies"),
  private_media: () => t("settings.plansLimitPrivateMedia"),
  upload_bytes: () => t("settings.plansLimitUploadBytes"),
  profile_checks: () => t("billing.limitProfileChecks"),
};
const FEATURE_ICONS: Record<string, ActionIconName> = {
  posts: "edit", public_posts: "audience", private_posts: "chat", public_media: "photo", private_media: "photo",
  videos: "video", upload_bytes: "storage", profile_checks: "shield",
  storage: "storage", events: "calendar", communities: "group",
};
/** The first usage rows: new posts, public (else private) media, public (else private) replies, storage. */
const USAGE_FIRST = [["posts"], ["public_media", "private_media"], ["public_posts", "private_posts"], ["storage"]];
const NONE = "–"; // i18n-ignore: a dash for "not included"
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

/**
 * One tier's limits, in the order of docs/specs/subscriptions.md section 3: new posts a day (Free:
 * replies only), public photo units, what a video counts, events, communities, storage.
 */
function tierLimits(plan: CatalogPlan, videoUnits: number): [string, string, string][] {
  const free = plan.id === "free";
  const posts = plan.limits.posts;
  const media = plan.limits.public_media;
  const rows: [string, string, string][] = [
    ["posts", LIMIT_LABEL.posts(), free || !posts ? t("billing.limitPublishNone") : limitText(posts)],
    ["public_media", LIMIT_LABEL.public_media(), !media || media.month === 0 ? NONE : limitText(media)],
    ["videos", t("billing.limitVideos"), free ? NONE : t("billing.limitVideosValue", { units: videoUnits })],
  ];
  const months = horizonMonths(plan);
  rows.push(["events", t("billing.limitEvents"), months ? t("billing.limitEventsValue", { months }) : NONE]);
  rows.push(["communities", t("billing.limitCommunities"), plan.id === "free" ? t("billing.limitCommunitiesJoin") : t("billing.limitCommunitiesHost")]);
  rows.push(["storage", t("billing.limitStorage"), formatBytes(storageCap(plan))]);
  return rows;
}

/** This month's usage rows: every metric the plan allows (new posts: today), then storage. */
function usageRows(quota: PostQuota): { id: string; label: string; used: number; limit: number; text: string }[] {
  const rows: { id: string; label: string; used: number; limit: number; text: string }[] = [];
  const names: UsageName[] = [...QUOTA_NAMES, "profile_checks"];
  for (const name of names) {
    const metric = name === "profile_checks" ? quota.quotas.profile_checks : quota.quotas[name];
    // A metric with only a day cap (new posts) shows today's use.
    const today = !metric?.month && !!metric?.day;
    const month: QuotaPeriod | null | undefined = today ? metric?.day : metric?.month;
    if (!month || !month.limit) continue;
    const n = (v: number) => (name === "upload_bytes" ? formatBytes(v) : formatNumber(v));
    const label = today && name === "posts" ? t("settings.plansLimitPostsToday") : LIMIT_LABEL[name]();
    rows.push({ id: name, label, used: month.used, limit: month.limit, text: t("billing.usageOf", { used: n(month.used), limit: n(month.limit) }) });
  }
  if (quota.storage?.limit) {
    const { used, limit } = quota.storage;
    rows.push({ id: "storage", label: t("billing.limitStorage"), used, limit, text: t("billing.usageOf", { used: formatBytes(used), limit: formatBytes(limit) }) });
  }
  return rows;
}

const PLAN_FOR: Record<PaidPlan, () => string> = {
  plus: () => t("billing.planForPlus"),
  pro: () => t("billing.planForPro"),
  max: () => t("billing.planForMax"),
};

export default function PlansSettings({ status, interval, onInterval, busy, notice, onChoose, onManage, quota, quotaLoading, onRetry }: PlansSettingsProps) {
  useLanguage();
  const [expanded, setExpanded] = useState(false);
  const [activeTier, setActiveTier] = useState(0);
  const carousel = useRef<HTMLUListElement>(null);
  if (!status && notice) return <BillingNotice notice={notice} onRetry={onRetry} />;
  if (!status) return <p className="plans-note" role="status" data-component="PlansSettings">{t("settings.plansLoading")}</p>;
  const { catalog } = status;
  const sub = status.subscription?.entitled ? status.subscription : null;
  const line = statusLine(status, date);
  const plus = catalog.plans.find(({ id }) => id === "plus");
  const yearlyFree = monthsFree(plus?.price ?? { month: 0, year: 0 });
  const inApp = status.source === "apple";
  const usage = quota ? usageRows(quota) : [];
  const firstUsage = USAGE_FIRST.map((keys) => keys.find((key) => usage.some((row) => row.id === key)))
    .flatMap((key) => usage.filter((row) => row.id === key));
  const orderedUsage = [...firstUsage, ...usage.filter((row) => !firstUsage.includes(row))];
  const displayedUsage = expanded ? orderedUsage : orderedUsage.slice(0, 4);
  const updateActiveTier = (list: HTMLUListElement) => {
    const cards = Array.from(list.children);
    const edge = list.getBoundingClientRect().left;
    const offsets = cards.map((card) => Math.abs(card.getBoundingClientRect().left - edge));
    setActiveTier(Math.max(0, offsets.indexOf(Math.min(...offsets))));
  };
  return (
    <section className="plans" aria-labelledby="plans-current" data-component="PlansSettings">
      <div className="plans-current" data-plan={status.plan} data-component="PlansSettings">
        <div className="plans-tier-head" data-component="PlansSettings">
          <h3 id="plans-current" data-component="PlansSettings">{planName(status.plan)}</h3>
          <span className="plans-badge" data-component="PlansSettings">{t("settings.plansYourPlan")}</span>
        </div>
        {line ? <p className={sub?.status === "past_due" ? "plans-warning" : "plans-note"} data-component="PlansSettings">{line}</p> : null}
        {status.promo_ending && status.promo_until ? (
          <p className="plans-promo-ending" role="status" data-plans-promo-ending data-component="PlansSettings">{t("billing.promoEnding", { date: date(status.promo_until) })}</p>
        ) : null}
        {inApp ? <>
          <p className="plans-note" data-component="PlansSettings">{t("billing.manageInAppStore", { plan: planName(status.plan) })}</p>
          <a className="button outline plans-icon-button" href={APP_STORE_SUBSCRIPTIONS} target="_blank" rel="noopener noreferrer" data-plans-app-store data-component="PlansSettings">
            <ActionIcon name="external" size={18} /><span data-component="PlansSettings">{t("billing.manageInAppStoreAction")}</span>
          </a>
        </> : status.manage ? <>
          <button type="button" className="button outline plans-icon-button" onClick={onManage} disabled={busy !== null} aria-busy={busy === "portal" || undefined} data-plans-manage data-component="PlansSettings">
            <ActionIcon name="paid" size={18} /><span data-component="PlansSettings">{busy === "portal" ? t("settings.plansOpening") : t("settings.plansManage")}</span>
          </button>
          <p className="plans-note" data-component="PlansSettings">{t("settings.plansManageNote")}</p>
        </> : null}
      </div>

      {notice ? <BillingNotice notice={notice} /> : null}

      {status.offer && plus && !inApp ? (
        <div className="plans-offer" data-plans-offer data-component="PlansSettings">
          <h4 data-component="PlansSettings">{t("settings.plansOfferTitle")}</h4>
          <p data-component="PlansSettings">{t("settings.plansOfferBody", { price: money(plus.price.month, catalog.currency) })}</p>
          {catalog.available ? (
            <button type="button" className="button primary" disabled={busy !== null} onClick={() => { onInterval("month"); onChoose("plus", "month"); }} data-component="PlansSettings">
              {busy === "plus" ? t("settings.plansOpening") : t("settings.plansOfferButton")}
            </button>
          ) : null}
        </div>
      ) : null}

      <div className="plans-usage" data-plans-usage data-component="PlansSettings">
          <h4 data-component="PlansSettings">{t("billing.usageTitle")}</h4>
          {usage.length ? <dl className="plans-limits" data-component="PlansSettings">
            {displayedUsage.map((row) => (
              <div key={row.id} className="plans-usage-row" data-usage={row.id} data-component="PlansSettings">
                <dt data-component="PlansSettings"><ActionIcon name={FEATURE_ICONS[row.id]} size={16} />{row.label}</dt>
                <dd data-component="PlansSettings">{row.text}</dd>
                <meter min={0} max={row.limit} value={Math.min(row.used, row.limit)} high={row.limit * 0.9} aria-label={row.label} data-component="PlansSettings" />
              </div>
            ))}
          </dl> : <p className="plans-note" role="status" data-component="PlansSettings">
            {quotaLoading ? t("billing.usageLoading") : t("settings.plansNoUsage")}
          </p>}
          {usage.length > 4 ? <button className="button outline plans-more" type="button" aria-expanded={expanded}
            onClick={() => setExpanded(!expanded)} data-component="PlansSettings">
            {t(expanded ? "settings.plansLessUsage" : "settings.plansAllUsage")}
          </button> : null}
          {usage.length > 0 ? <p className="plans-note" data-component="PlansSettings">{t("settings.plansUsageUntil", { date: date(status.quota_month_ends_at) })}</p> : null}
        </div>

      <h4 className="plans-heading" data-component="PlansSettings">{t("settings.plansCompare")}</h4>
      <div className="plans-toggle" role="radiogroup" aria-label={t("settings.plansBilling")} data-component="PlansSettings">
        {(["month", "year"] as const).map((value) => (
          <button key={value} type="button" role="radio" aria-checked={interval === value} className="button outline" data-interval={value}
            onClick={() => onInterval(value)} data-component="PlansSettings">
            <span className="plans-toggle-label" data-component="PlansSettings">
              {value === "month" ? t("settings.plansMonthly") : t("settings.plansYearly")}
            </span>
            {value === "year" && yearlyFree > 0 ? <small data-component="PlansSettings">{t("settings.plansMonthsFree", { count: yearlyFree })}</small> : null}
          </button>
        ))}
      </div>

      {!catalog.available ? <BillingNotice notice={{ kind: "info", text: t("settings.plansUnavailable") }} onRetry={onRetry} /> : null}
      {!catalog.plans.length ? <p className="plans-note" role="status" data-component="PlansSettings">{t("settings.plansNoCatalog")}</p> : null}
      <ul className="plans-tiers" ref={carousel} onScroll={(event) => updateActiveTier(event.currentTarget)} data-component="PlansSettings">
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
                {inForce ? <span className="plans-badge" data-component="PlansSettings">{t("settings.plansYourPlan")}</span>
                  : null}
                {plan.id === "plus" ? <span className="plans-badge plans-recommended" data-component="PlansSettings">{t("billing.planRecommended")}</span> : null}
              </div>
              <p className="plans-for" data-component="PlansSettings">{paid ? PLAN_FOR[plan.id as PaidPlan]() : t("settings.plansForFree")}</p>
              <p className="plans-price" data-component="PlansSettings">{price.main}{price.sub ? <small data-component="PlansSettings">{price.sub}</small> : null}</p>
              <dl className="plans-limits" data-component="PlansSettings">
                {tierLimits(plan, catalog.units?.video ?? 5).map(([id, label, value]) => (
                  <div key={id} data-limit={id} data-component="PlansSettings">
                    <dt data-component="PlansSettings"><ActionIcon name={FEATURE_ICONS[id]} size={16} />{label}</dt>
                    <dd data-component="PlansSettings">{value}</dd>
                  </div>
                ))}
              </dl>
              {action && catalog.available && paid && !inApp ? (
                <button type="button" className={rank(plan.id) > rank(status.plan) ? "button primary" : "button outline"} disabled={busy !== null}
                  aria-busy={busy === plan.id || undefined} onClick={() => onChoose(plan.id as PaidPlan)} data-choose={plan.id} data-component="PlansSettings">
                  {busy === plan.id ? t("settings.plansOpening") : action}
                </button>
              ) : null}
            </li>
          );
        })}
      </ul>

      {catalog.plans.length > 1 ? <div className="plans-dots" data-component="PlansSettings">
        {catalog.plans.map((plan, index) => <button key={plan.id} className="plans-dot" type="button"
          aria-label={t("settings.plansShowTier", { plan: planName(plan.id) })} aria-current={index === activeTier || undefined}
          onClick={() => carousel.current?.children[index]?.scrollIntoView({
            block: "nearest", inline: "start",
            behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth",
          })} data-component="PlansSettings" />)}
      </div> : null}
      <p className="plans-note" data-component="PlansSettings">{t("billing.upgradeLead")}</p>
      <p className="plans-note" data-component="PlansSettings">{t("settings.plansVatNote")}</p>
      <p className="plans-note" data-plans-currency-note>{t("settings.plansCurrencyNote")}</p>
    </section>
  );
}

function BillingNotice({ notice, onRetry }: { notice: PlansNotice; onRetry?: () => void }) {
  return <div className={`plans-notice ${notice.kind}`} role={notice.kind === "error" ? "alert" : "status"} data-component="PlansSettings">
    <ActionIcon name="history" size={20} />
    <span data-component="PlansSettings">{notice.text}</span>
    {onRetry ? <button type="button" className="button outline" onClick={onRetry} data-component="PlansSettings">{t("billing.retry")}</button> : null}
  </div>;
}

/** Settings → Plan: with the new plans on, whoever pays for nothing sees Guest against Plus. */
export function PlansPage({ overview }: { overview?: OverviewWays }) {
  const billing = useBilling();
  // A return from Checkout is finished by the page that reads it, which also shows the result.
  const [returning] = useState(billingReturnPending);
  const plus = billing?.catalog.plans.find(({ id }) => id === "plus");
  // Unknown until the page below has loaded it: whoever pays must not see the overview first.
  if (!GUEST_PLUS || !overview || returning || billing?.plan !== "free" || !plus) return <AccountPlansPage />;
  return <OverviewPage price={plus.price} currency={billing.catalog.currency} {...overview} />;
}

interface OverviewWays { onBack: () => void; onGuest: () => void }

/** A page of its own over the whole window, as on the boards: Settings' column is too narrow for both plans. */
function OverviewPage({ price, currency, onBack, onGuest }: Pick<PlansOverviewProps, "price" | "currency"> & OverviewWays) {
  const dialog = useRef<HTMLDialogElement>(null);
  useEffect(() => { dialog.current?.showModal(); }, []);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const api = backend().billing;
  return <dialog ref={dialog} className="plans-overview-page" aria-label={t("billing.overviewTitle")}
    onCancel={(event) => { event.preventDefault(); onBack(); }}><PlansOverview price={price} currency={currency} fileDeletion={FILE_DELETION} busy={busy} error={error}
    onBack={onBack} onGuest={onGuest}
    onPlus={() => {
      if (!api) { openAccountSheet(); return; }
      setBusy(true);
      setError(null);
      api.checkout("plus", "month").then(({ url }) => { startPlusSignup(); window.location.assign(url); }).catch((failure: Error) => {
        setBusy(false);
        setError(friendlyError(failure, t("settings.plansError")));
      });
    }} /></dialog>;
}

/** The live page: loads the plan, handles the return from Stripe and opens its pages. */
function AccountPlansPage() {
  const client = backend();
  const api = client.billing;
  const hasBilling = Boolean(api);
  const [status, setStatus] = useState<BillingStatus | null>(null);
  const [interval, setInterval] = useState<BillingInterval>("month");
  const [busy, setBusy] = useState<PaidPlan | "portal" | null>(null);
  const [notice, setNotice] = useState<PlansNotice | null>(null);
  const [quota, setQuota] = useState<PostQuota | null>(null);
  const [quotaLoading, setQuotaLoading] = useState(true);
  const [reload, setReload] = useState(0);

  useEffect(() => {
    const api = client.billing;
    if (!api) return;
    let live = true;
    const url = new URL(window.location.href);
    // Taken once (billing.ts): start-up navigation may already have changed the URL.
    const back = takeBillingReturn();
    const checkout = back?.checkout ?? url.searchParams.get("checkout");
    const session = back?.session ?? url.searchParams.get("session_id");
    const changed = back?.changed || url.searchParams.get("change") || url.searchParams.get("portal");
    for (const key of ["checkout", "session_id", "change", "portal"]) url.searchParams.delete(key);
    if (checkout || changed) window.history.replaceState(window.history.state, "", url);
    const load = checkout === "success" && session ? api.finish(session) : api.status();
    load.then((next) => {
      if (!live) return;
      if (!next) {
        setNotice({ kind: "error", text: t("settings.plansNoCatalog") });
        return;
      }
      setStatus(next);
      // The rest of the app (the upgrade sheet's gate) follows the fresh status.
      billingState.status = next;
      if (next.subscription?.interval) setInterval(next.subscription.interval);
      if (checkout === "success") {
        setNotice(next.subscription?.entitled
          ? { kind: "ok", text: t("settings.plansCheckoutDone", { plan: planName(next.plan) }) }
          : { kind: "info", text: t("settings.plansCheckoutPending") });
      } else if (checkout === "cancel") setNotice({ kind: "info", text: t("settings.plansCheckoutCancelled") });
      else if (changed) setNotice({ kind: "ok", text: t("settings.plansChangeDone") });
    }).catch((error: Error) => live && setNotice({ kind: "error", text: friendlyError(error, t("settings.plansError")) }));
    return () => { live = false; };
  }, [client, hasBilling, reload]);

  useEffect(() => {
    let live = true;
    const request = backend().posts.quota?.();
    if (!request) setQuotaLoading(false);
    void request?.then((q) => live && setQuota(q ?? null)).catch(() => live && setQuota(null)).finally(() => live && setQuotaLoading(false));
    return () => { live = false; };
  }, [reload]);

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
      onChoose={(plan, chosenInterval = interval) => open(plan, () => api.checkout(plan, chosenInterval))}
      onManage={() => open("portal", () => api.portal())}
      quota={quota}
      quotaLoading={quotaLoading}
      onRetry={() => { setNotice(null); setQuotaLoading(true); setReload(reload + 1); }}
    />
  );
}
