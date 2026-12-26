/**
 * Settings > Privacy > Lockdown mode (docs/specs/lockdown.md LD-3): the first row, with "Off" or
 * "On". It opens the lockdown sheet; nothing changes until it is confirmed there. Native:
 * LockdownSettingsView.swift.
 */
import { useEffect, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import { useStore } from "#lib/store";
import { notify } from "#lib/demo";
import { loadLockdown, lockdownState, setLockdown, type PlanStep } from "#lib/lockdown";
import { needsAppCode } from "#lib/app-lock";
import AppLockPinSheet from "./AppLockPinSheet";
import LockdownSheet, { type LockdownSheetMode } from "./LockdownSheet";
import Lucide from "./Lucide";
import { SettingsRow, SettingsSection } from "./SettingsRow";

export interface LockdownSettingProps {
  /** Sends one ordinary setting through its normal call (spaced, never as one batch). */
  apply?: (step: PlanStep) => Promise<void>;
  /** After switching off: open the face photo editor. */
  onAddPhoto?: () => void;
}

export default function LockdownSetting({ apply, onAddPhoto }: LockdownSettingProps) {
  useLanguage();
  useStore();
  const [sheet, setSheet] = useState<LockdownSheetMode | null>(null);
  const [busy, setBusy] = useState(false);
  const [choosePin, setChoosePin] = useState(false);
  useEffect(() => { if (!lockdownState.loaded) void loadLockdown().catch(() => undefined); }, []);
  const on = lockdownState.on;

  async function confirm(places: "keep" | "blur" | "delete") {
    const next = sheet === "on";
    setBusy(true);
    try {
      await setLockdown(next, places, apply);
      setSheet(null);
      // Lockdown's own code (LD-12): offered at once unless this browser already has an app lock.
      if (next && needsAppCode()) setChoosePin(true);
      if (!next) notify(t("privacy.lockdownOffPhoto"), onAddPhoto ? { label: t("profile.stepTitleFace"), run: onAddPhoto } : undefined);
    } catch {
      notify(t("privacy.lockdownSaveFailed"));
    } finally {
      setBusy(false);
    }
  }
  return (
    <SettingsSection icon="shield" title={t("privacy.lockdownSection")} testId="privacy-lockdown">
      <SettingsRow icon={<Lucide name="shield" size={21} />} label={t("privacy.lockdownSetting")} value={on ? t("common.on") : t("common.off")}
        disabled={!lockdownState.loaded || busy} testId="lockdown-setting" onClick={() => setSheet(on ? "off" : "on")} />
      {sheet ? <LockdownSheet mode={sheet} askPlaces busy={busy} onClose={() => setSheet(null)} onConfirm={(places) => void confirm(places)} /> : null}
      {choosePin ? <AppLockPinSheet after={0} lead={t("privacy.lockdownCodeLead")} onClose={() => setChoosePin(false)} /> : null}
    </SettingsSection>
  );
}
