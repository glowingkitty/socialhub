/**
 * Choose the PIN of this browser's app lock (lib/app-lock.ts). Settings → Security offers "Lock
 * after"; turning lockdown on (docs/specs/lockdown.md LD-12) opens it with `lead` and always locks
 * at once. Native: AppCodeSetupSheet (AppCodeLock.swift).
 */
import { useState, type FormEvent } from "react";
import { enableAppLock, LOCK_AFTER } from "#lib/app-lock";
import { t } from "#lib/i18n";
import BottomSheet from "./BottomSheet";
import SettingsGlyph from "./SettingsGlyph";
import { SettingsChoiceRows, type ChoiceOption } from "./SettingsRow";
import "./PrivacyDialogs.css";
import "./SecuritySettings.css";

/** "Immediately", "After 5 minutes", "After 1 hour" (Apple `AppLockAfter.label`). */
export function lockAfterLabel(seconds: number) {
  if (seconds <= 0) return t("settings.lockImmediately");
  return seconds % 3600 === 0 ? t("settings.lockAfterHours", { count: seconds / 3600 }) : t("settings.lockAfterMinutes", { count: Math.round(seconds / 60) });
}
export const lockAfterOptions = (): ChoiceOption<string>[] =>
  LOCK_AFTER.map(({ seconds }) => ({ value: String(seconds), label: lockAfterLabel(seconds), icon: <SettingsGlyph name="clock" /> }));

export interface AppLockPinSheetProps {
  /** Why a PIN is asked for (lockdown). */
  lead?: string;
  /** Seconds without use before it locks; with `onAfter` the person chooses it here. */
  after: number;
  onAfter?: (seconds: number) => void;
  describeError?: (error: unknown) => string;
  onClose: () => void;
}

export default function AppLockPinSheet({ lead, after, onAfter, describeError, onClose }: AppLockPinSheetProps) {
  const [pin, setPin] = useState("");
  const [repeat, setRepeat] = useState("");
  const [error, setError] = useState("");
  async function save(event: FormEvent) {
    event.preventDefault();
    if (!/^\d{6,12}$/.test(pin)) return setError(t("settings.errorPin"));
    if (pin !== repeat) return setError(t("settings.pinsDiffer"));
    try {
      await enableAppLock(pin, after);
      onClose();
    } catch (failure) {
      setError(describeError?.(failure) ?? t("privacy.saveSettingFailed"));
    }
  }
  const field = (label: string, value: string, change: (value: string) => void) =>
    <label className="privacy-field"><span>{label}</span>
      <input type="password" inputMode="numeric" autoComplete="new-password" maxLength={12} value={value} onChange={(event) => change(event.currentTarget.value.replace(/\D/g, ""))} /></label>;
  return <BottomSheet heading={t("settings.choosePin")} onClose={onClose} className="settings-sheet" data-component="AppLockPin">
    <form className="security-pin settings-sheet-body" onSubmit={(event) => void save(event)} noValidate aria-label={t("settings.choosePin")}>
      {lead ? <p>{lead}</p> : null}
      {field(t("settings.pin"), pin, setPin)}
      {field(t("settings.repeatPin"), repeat, setRepeat)}
      {onAfter ? <>
        <p className="settings-sheet-caption">{t("settings.appLockAfter")}</p>
        <SettingsChoiceRows label={t("settings.appLockAfter")} value={String(after)} options={lockAfterOptions()} onChange={(value) => onAfter(Number(value))} />
      </> : null}
      {error ? <p className="privacy-error" role="alert">{error}</p> : null}
      <div className="security-actions">
        <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
        <button type="submit" className="button primary">{t("settings.turnOn")}</button>
      </div>
    </form>
  </BottomSheet>;
}
