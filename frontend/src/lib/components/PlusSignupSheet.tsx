/** Signing up for Plus, after the account is there: the way to payment and "You have Plus". Behind `GUEST_PLUS`. */
import { useEffect, useRef, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { money, statusLine, takeBillingReturn, type BillingReturn, type BillingStatus } from "#lib/billing";
import { endPlusSignup, leaveForPayment, plusSignup, plusStep } from "#lib/plus-signup";
import { billingState } from "#lib/upgrade";
import { useStore } from "#lib/store";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import Lucide, { type LucideName } from "./Lucide";
import "./KeepSafeSheet.css";
import "./PlusSignupSheet.css";

export interface KeptCounts { people: number; chats: number; notes: number }
export interface PlusSignupSheetProps {
  view: "opening" | "stopped" | "unconfirmed" | "error" | "done";
  /** What is still here, on "You have Plus". */
  kept: KeptCounts;
  /** "€3 a month, stop any time", or until when Plus is free. */
  price: string | null;
  error?: string | null;
  /** To payment again, or ask again whether it arrived. */
  onRetry: () => void;
  onClose: () => void;
}

export default function PlusSignupSheet({ view, kept, price, error, onRetry, onClose }: PlusSignupSheetProps) {
  useLanguage();
  const heading = { opening: t("billing.plusOpening"), stopped: t("billing.plusStopped"), unconfirmed: t("billing.plusUnconfirmed"), error: t("billing.plusErrorTitle"), done: t("billing.plusDone") }[view];
  const note = { opening: null, stopped: t("billing.plusStoppedNote"), unconfirmed: t("billing.plusUnconfirmedNote"), error: error ?? null, done: t("billing.plusDoneNote") }[view];
  const rows: [LucideName, number, string][] = [
    ["users-round", kept.people, t("billing.plusKeptPeople", { count: kept.people })],
    ["message-circle", kept.chats, t("billing.plusKeptChats", { count: kept.chats })],
    ["pencil", kept.notes, t("billing.plusKeptNotes", { count: kept.notes })],
  ];
  return <BottomSheet className={`keep-safe plus-signup plus-signup-${view}`} heading={heading} note={note} tint="#6b3a28" closeDisabled={view === "opening"}
    onClose={onClose} data-component="PlusSignupSheet"
    footer={<div className="keep-safe-actions">
      {view === "done" ? <>
        <ul className="plus-signup-rows">
          {rows.filter(([, count]) => count > 0).map(([icon, , label]) => <li key={icon}><Lucide name={icon} size={20} />{label}</li>)}
          <li><Lucide name="monitor-smartphone" size={20} />{t("billing.plusDevices")}</li>
        </ul>
        {price ? <p>{price}</p> : null}
        <MainButton icon="check" label={t("common.done")} onClick={onClose} />
      </> : view === "opening" ? <p role="status">{t("settings.plansOpening")}</p> : <>
        <MainButton icon={view === "unconfirmed" ? "refresh-cw" : "credit-card"} label={view === "unconfirmed" ? t("billing.plusCheckAgain") : t("billing.plusPay")} onClick={onRetry} />
        <button type="button" className="keep-safe-later" onClick={onClose}>{t("onboarding.notNow")}</button>
      </>}
    </div>} />;
}

/** Runs while a sign-up for Plus is under way; `kept` is read when it is done. */
export function PlusSignupHost({ kept }: { kept: KeptCounts }) {
  useStore();
  const [view, setView] = useState<PlusSignupSheetProps["view"]>("opening");
  const [status, setStatus] = useState<BillingStatus | null>(null);
  const [error, setError] = useState<string | null>(null);
  const back = useRef<BillingReturn | null>(null);
  const started = useRef(false);
  async function run(again: boolean) {
    const api = backend().billing;
    if (!api) return endPlusSignup();
    setView("opening");
    try {
      const ret = back.current;
      const next = ret?.checkout === "success" && ret.session ? await api.finish(ret.session) : await api.status();
      if (!next) throw new Error("billing_unavailable");
      billingState.status = next;
      setStatus(next);
      // "Go to payment" after stopping starts over; asking again after paying never pays twice.
      const step = plusStep(next, again && ret?.checkout !== "success" ? null : ret, !again && plusSignup.left);
      if (step !== "pay") return setView(step);
      const { url } = await api.checkout("plus", "month");
      leaveForPayment();
      window.location.assign(url);
    } catch (failure) {
      // Paid in another tab meanwhile: the server refuses a second payment and has the plan.
      const now = await api.status().catch(() => null);
      if (now && now.plan !== "free") {
        billingState.status = now;
        setStatus(now);
        return setView("done");
      }
      setError(friendlyError(failure, t("settings.plansError")));
      setView(back.current?.checkout === "success" ? "unconfirmed" : "error");
    }
  }
  useEffect(() => {
    if (!plusSignup.pending || started.current) return;
    started.current = true;
    back.current = takeBillingReturn();
    if (back.current) {
      const url = new URL(window.location.href);
      for (const key of ["settings", "checkout", "session_id", "change", "portal"]) url.searchParams.delete(key);
      window.history.replaceState(window.history.state, "", url);
    }
    void run(false);
  }, [plusSignup.pending]);
  // The browser's Back can bring this page back as it was left, still saying "Now the payment".
  useEffect(() => {
    const shown = (event: PageTransitionEvent) => { if (event.persisted && plusSignup.left) void run(false); };
    window.addEventListener("pageshow", shown);
    return () => window.removeEventListener("pageshow", shown);
  }, []);
  if (!plusSignup.pending) return null;
  const plus = status?.catalog.plans.find(({ id }) => id === "plus");
  const price = status?.subscription?.entitled && status.subscription.interval === "month" && plus
    ? t("billing.keepSafePrice", { price: money(plus.price.month, status.catalog.currency) })
    : status ? statusLine(status, (iso) => formatDate(iso, { day: "numeric", month: "long", year: "numeric" })) : null;
  return <PlusSignupSheet view={view} kept={kept} price={price} error={error} onRetry={() => void run(true)} onClose={() => { started.current = false; endPlusSignup(); }} />;
}
