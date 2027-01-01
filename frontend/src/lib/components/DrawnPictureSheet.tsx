/**
 * The picture step without a photo as a full screen: during signup after "I'd rather not", and later
 * from the own profile while Lockdown mode is on (docs/specs/drawn-pictures.md). Using a drawing
 * turns Lockdown mode on; adding a picture instead leaves it. Native: DrawnPictureSheet.swift.
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import { needsAppCode } from "#lib/app-lock";
import { notify } from "#lib/demo";
import type { DrawnPicture } from "#lib/drawn-pictures/drawn-picture";
import { ownDrawing, saveOwnDrawing } from "#lib/drawn-pictures/own";
import { t } from "#lib/i18n";
import { lockdownState, setLockdown, type PlaceChoice } from "#lib/lockdown";
import { useStore } from "#lib/store";
import AppLockPinSheet from "./AppLockPinSheet";
import DrawnPicturePicker, { type DrawnPicturePickerProps } from "./DrawnPicturePicker";
import LockdownSheet, { type LockdownSheetMode } from "./LockdownSheet";
import Lucide from "./Lucide";

export default function DrawnPictureSheet({ seenBy, order, onClose, onAddPicture }: Pick<DrawnPicturePickerProps, "seenBy" | "order"> & {
  onClose: () => void;
  /** Lockdown mode is off (again): the normal way, with a photo of the face. */
  onAddPicture: () => void;
}) {
  useStore();
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const [sheet, setSheet] = useState<LockdownSheetMode | null>(null);
  const [choosePin, setChoosePin] = useState(false);
  const on = lockdownState.on;

  async function use(picture: DrawnPicture) {
    setBusy(true);
    setFailed(false);
    try {
      const turnOn = !lockdownState.on;
      if (turnOn) await setLockdown(true, "keep");
      await saveOwnDrawing(picture);
      if (turnOn && needsAppCode()) setChoosePin(true);
      else onClose();
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  }
  async function change(mode: LockdownSheetMode, places: PlaceChoice) {
    setBusy(true);
    try {
      await setLockdown(mode === "on", places);
      setSheet(null);
      if (mode === "off") onAddPicture();
      else if (needsAppCode()) setChoosePin(true);
    } catch {
      notify(t("privacy.lockdownSaveFailed"));
    } finally {
      setBusy(false);
    }
  }
  return <Modal className="drawn-sheet" aria-label={t("drawings.sheetName")} onClose={() => { if (!busy) onClose(); }}>
    <button type="button" className="drawn-close" aria-label={t("common.close")} disabled={busy} onClick={onClose}><Lucide name="x" size={22} /></button>
    <DrawnPicturePicker saved={ownDrawing.picture} seenBy={seenBy} order={order} turnsOnLockdown={!on} busy={busy} failed={failed}
      onLockdownInfo={() => setSheet("on")} onUse={(picture) => void use(picture)} onAddPicture={() => (on ? setSheet("off") : onAddPicture())} />
    {sheet ? <LockdownSheet mode={sheet} busy={busy} onClose={() => setSheet(null)} onConfirm={(places) => void change(sheet, places)} /> : null}
    {choosePin ? <AppLockPinSheet after={0} lead={t("privacy.lockdownCodeLead")} onClose={() => { setChoosePin(false); if (ownDrawing.picture) onClose(); }} /> : null}
  </Modal>;
}
