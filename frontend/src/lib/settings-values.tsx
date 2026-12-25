/**
 * The short current values beside the rows of the refined settings menu (`R2Settings`): plan,
 * connected networks, space used, last backup. Unknown or still loading shows nothing; a value is
 * never guessed.
 */
import { useEffect, useState, type ReactNode } from "react";
import CrosspostPlatformIcon from "./components/CrosspostPlatformIcon";
import { backend } from "./backend";
import { planName } from "./billing";
import { formatBytes } from "./chat-files";
import { bufferState, serviceName, usable } from "./crosspost";
import { formatDate, formatList, formatRelative } from "./i18n/format";
import { mediaStoreAvailable, mediaUsage, onMediaStoreChange } from "./media-store";
import { refreshBilling, useBilling } from "./upgrade";

const DAY = 86_400_000;
const midnight = (at: number) => new Date(at).setHours(0, 0, 0, 0);
/** "today", "yesterday", "3 days ago", then the date. */
export function backupDay(at: number, now = Date.now()): string {
  const days = Math.round((midnight(now) - midnight(at)) / DAY);
  const text = days < 7 ? formatRelative(midnight(at), midnight(now), { numeric: "auto", style: "long" }) : formatDate(at, { day: "numeric", month: "short" });
  return text.slice(0, 1).toLocaleUpperCase() + text.slice(1);
}

export interface SettingsRowValue { value?: string; adornment?: ReactNode }

export function useSettingsValues(): Record<string, SettingsRowValue | undefined> {
  const billing = useBilling();
  const [used, setUsed] = useState<number | null>(null);
  const [backup, setBackup] = useState<number | null>(null);
  useEffect(() => {
    let alive = true;
    const count = () => void mediaUsage().then(({ total }) => alive && setUsed(total), () => {});
    void refreshBilling();
    void backend().history?.status().then(({ cloud, localAt }) => alive && setBackup(Math.max(cloud?.at ?? 0, localAt ?? 0)), () => {});
    if (mediaStoreAvailable()) count();
    const stop = onMediaStoreChange(count);
    return () => { alive = false; stop(); };
  }, []);
  const networks = [...new Set((bufferState.view?.connected ? bufferState.view.channels ?? [] : []).filter(usable).map(({ service }) => service))];
  return {
    plan: billing ? { value: planName(billing.plan) } : undefined,
    storage: used ? { value: formatBytes(used) } : undefined,
    backups: backup ? { value: backupDay(backup) } : undefined,
    connected: networks.length ? { adornment: <span className="settings-networks" role="img" aria-label={formatList(networks.map(serviceName))}>
      {networks.slice(0, 3).map((service) => <span key={service}><CrosspostPlatformIcon service={service} /></span>)}
    </span> } : undefined,
  };
}
