/**
 * When Plus ends (Guest and Plus): keep Plus, or go on as a guest on one device. The others are paused
 * and keep everything; nothing is deleted. `DevicePausedPage` is what a paused device shows instead of
 * the app. Behind `GUEST_PLUS`; the server decides (`device_choice`).
 */
import { useEffect, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import { backend } from "#lib/backend";
import { session } from "#lib/backend/real";
import { friendlyError } from "#lib/backend/errors";
import type { SecurityDevice } from "#lib/backend/types";
import { money, type BillingStatus } from "#lib/billing";
import { setDevicePaused } from "#lib/device-pause";
import { GUEST_PLUS } from "#lib/guest-plus";
import { leaveForPayment } from "#lib/plus-signup";
import { useStore } from "#lib/store";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import HistorySetup, { SETUP_COPY } from "./HistorySetup";
import Lucide from "./Lucide";
import { securityDay } from "./SecuritySettings";
import "./KeepSafeSheet.css";
import "./PlusEndedSheet.css";

type Device = Pick<SecurityDevice, "id" | "label" | "current" | "last_seen_at">;
const plusPrice = (status: BillingStatus | null) => {
  const plus = status?.catalog.plans.find(({ id }) => id === "plus");
  return plus ? t("billing.keepSafePrice", { price: money(plus.price.month, status!.catalog.currency) }) : null;
};

export interface PlusEndedSheetProps {
  devices: Device[];
  /** They had Plus (paid or the free first month); otherwise nothing "ended". */
  hadPlus: boolean;
  price: string | null;
  busy?: boolean;
  error?: string | null;
  onPlus: () => void;
  onDevice: (device: Device) => void;
  /** Bring chats over from another device first. */
  onHistory: () => void;
  onClose: () => void;
}

export default function PlusEndedSheet({ devices, hadPlus, price, busy, error, onPlus, onDevice, onHistory, onClose }: PlusEndedSheetProps) {
  useLanguage();
  const [chosen, setChosen] = useState<Device | null>(null);
  if (chosen) return <BottomSheet className="keep-safe plus-ended" tint="#6b3a28" closeDisabled={busy} onClose={onClose} data-component="PlusEndedSheet"
    heading={chosen.current ? t("billing.endedConfirmThis") : t("billing.endedConfirm", { device: chosen.label })} note={t("billing.endedConfirmNote")}
    footer={<div className="keep-safe-actions">
      {error ? <p role="alert">{error}</p> : null}
      <MainButton icon="check" label={t("billing.endedGoOn")} disabled={busy} onClick={() => onDevice(chosen)} />
      {chosen.current ? <button type="button" className="keep-safe-copy" disabled={busy} onClick={onHistory}><Lucide name="message-circle" size={20} />{t("billing.endedHistory")}</button> : null}
      <button type="button" className="keep-safe-later" disabled={busy} onClick={() => setChosen(null)}>{t("common.back")}</button>
    </div>} />;
  return <BottomSheet className="keep-safe plus-ended" tint="#6b3a28" heading={hadPlus ? t("billing.endedTitle") : t("billing.oneDeviceTitle")} note={hadPlus ? t("billing.endedNote") : t("billing.oneDeviceNote")} closeDisabled={busy}
    onClose={onClose} data-component="PlusEndedSheet"
    footer={<div className="keep-safe-actions">
      {error ? <p role="alert">{error}</p> : null}
      <MainButton icon="sparkles" label={hadPlus ? t("billing.endedKeep") : t("billing.plusSignUp")} disabled={busy} onClick={onPlus} />
      {price ? <p>{price}</p> : null}
      <h3>{t("billing.endedGuest")}</h3>
      <ul className="plus-ended-devices">{devices.map((device) => <li key={device.id}>
        <button type="button" disabled={busy} onClick={() => setChosen(device)}>
          <Lucide name="monitor-smartphone" size={20} />
          <span>{device.label}<small>{device.current ? t("settings.securityThisDevice") : t("settings.deviceActive", { day: securityDay(device.last_seen_at) })}</small></span>
          <Lucide name="chevron-right" size={20} />
        </button>
      </li>)}</ul>
      <button type="button" className="keep-safe-later" disabled={busy} onClick={onClose}>{t("onboarding.notNow")}</button>
    </div>} />;
}

async function payForPlus() {
  const { url } = await backend().billing!.checkout("plus", "month");
  leaveForPayment();
  window.location.assign(url);
}

/** Asks once per start while the account has no plan and several devices are in use. */
export function PlusEndedHost({ onHistory }: { onHistory: () => void }) {
  const [status, setStatus] = useState<BillingStatus | null>(null);
  const [devices, setDevices] = useState<Device[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    let gone = false;
    const { billing, security } = backend();
    if (!GUEST_PLUS || !billing || !security) return;
    void (async () => {
      const found = await billing.status();
      if (found?.device_choice !== "choose") return;
      const list = await security.devices();
      if (!gone) { setStatus(found); setDevices(list); }
    })().catch(() => undefined); // asked again at the next start
    return () => { gone = true; };
  }, []);
  async function run(task: () => Promise<void>) {
    setBusy(true);
    setError(null);
    try { await task(); } catch (failure) { setError(friendlyError(failure, t("settings.plansError"))); } finally { setBusy(false); }
  }
  if (!devices) return null;
  return <PlusEndedSheet devices={devices} hadPlus={!!(status?.subscription || status?.offer)} price={plusPrice(status)} busy={busy} error={error} onPlus={() => void run(payForPlus)}
    onDevice={(device) => void run(async () => {
      await backend().security!.useOnly(device.id);
      setDevices(null);
      if (!device.current) setDevicePaused(true);
    })}
    onHistory={() => { setDevices(null); onHistory(); }} onClose={() => setDevices(null)} />;
}

export interface DevicePausedProps { price: string | null; busy?: boolean; error?: string | null; onPlus: () => void; onUseHere: () => void;
  /** Get what was written meanwhile from the device in use, before this one takes over. */
  onHistory: () => void; done?: string | null }
export function DevicePausedPage({ price, busy, error, onPlus, onUseHere, onHistory, done }: DevicePausedProps) {
  useLanguage();
  return <main className="device-paused" data-component="DevicePausedPage"><section aria-labelledby="device-paused-title">
    <Lucide name="monitor-smartphone" size={44} />
    <h1 id="device-paused-title">{t("billing.pausedTitle")}</h1>
    <p>{t("billing.pausedNote")}</p>
    {error ? <p role="alert">{error}</p> : null}
    <MainButton icon="sparkles" label={t("billing.pausedPlus")} disabled={busy} onClick={onPlus} />
    {price ? <p><small>{price}</small></p> : null}
    <button type="button" className="device-paused-here" disabled={busy} onClick={onUseHere}>{t("billing.pausedHere")}</button>
    <button type="button" className="device-paused-history" disabled={busy} onClick={onHistory}>{t("billing.pausedHistory")}</button>
    {done ? <p role="status">{done}</p> : null}
  </section></main>;
}

/** Used again: a fresh start, as after any time away. */
function goOn() {
  setDevicePaused(false);
  window.location.reload();
}

/** The page with its actions. It looks again whenever the person comes back to it. */
export function DevicePausedHost() {
  useStore();
  const ready = session.phase === "signed_in";
  const [status, setStatus] = useState<BillingStatus | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    const look = () => {
      if (!ready || document.visibilityState !== "visible") return;
      backend().billing?.status().then((found) => {
        setStatus(found);
        if (found && found.device_choice !== "paused") goOn();
      }).catch(() => undefined); // offline: looks again later
    };
    look();
    const timer = setInterval(look, 30_000);
    document.addEventListener("visibilitychange", look);
    return () => { clearInterval(timer); document.removeEventListener("visibilitychange", look); };
  }, [ready]);
  const run = (task: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    task().catch((failure) => setError(friendlyError(failure, t("settings.plansError")))).finally(() => setBusy(false));
  };
  const [asking, setAsking] = useState(false);
  const [done, setDone] = useState<string | null>(null);
  return <><DevicePausedPage done={done} onHistory={() => setAsking(true)} price={plusPrice(status)} busy={busy} error={error} onPlus={() => run(payForPlus)}
    onUseHere={() => run(async () => { await backend().security!.useOnly(); goOn(); })} />
    {asking && backend().history ? <HistorySetup history={backend().history!} onDone={(count) => setDone(SETUP_COPY.done(count))} onClose={() => setAsking(false)} /> : null}</>;
}
