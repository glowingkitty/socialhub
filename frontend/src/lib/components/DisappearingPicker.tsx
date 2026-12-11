/**
 * Disappearing messages picker (owner, 6 Dec 2026; docs/specs/disappearing-messages.md): Off,
 * 30 seconds … 4 weeks, the current one checked. Opened from chat info and from the line at the
 * top of the chat. Read-only for members of a group who aren't admins.
 * Apple: `DisappearingPickerView` (same options and wording).
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import { disappearingAdminsOnly, disappearingNote, DISAPPEARING_OPTIONS } from "#lib/disappearing";
import { t, useLanguage } from "#lib/i18n";
import "./DisappearingPicker.css";

interface Props {
  seconds: number;
  canChange: boolean;
  onChoose: (seconds: number) => Promise<void> | void;
  onClose: () => void;
}

export default function DisappearingPicker({ seconds, canChange, onChoose, onClose }: Props) {
  useLanguage();
  const [busy, setBusy] = useState(false);
  async function choose(value: number) {
    if (!canChange || busy) return;
    if (value === seconds) { onClose(); return; }
    setBusy(true);
    try { await onChoose(value); onClose(); } finally { setBusy(false); }
  }
  return (
    <Modal aria-label={t("chats.disappearingTitle")} onClose={onClose} className="modal disappearing-picker" data-component="DisappearingPicker">
      <section className="dp-body" data-component="DisappearingPicker">
        <h2 data-component="DisappearingPicker">{t("chats.disappearingTitle")}</h2>
        <p className="dp-note" data-component="DisappearingPicker">{disappearingNote()}</p>
        {!canChange ? <p className="dp-note dp-admins" role="note" data-component="DisappearingPicker">{disappearingAdminsOnly()}</p> : null}
        <div className="dp-options" role="radiogroup" aria-label={t("chats.a11yDisappearAfter")} aria-disabled={!canChange || undefined} data-component="DisappearingPicker">
          {DISAPPEARING_OPTIONS.map((option) => (
            <button key={option.seconds} type="button" role="radio" aria-checked={option.seconds === seconds}
              disabled={!canChange || busy} onClick={() => void choose(option.seconds)} data-component="DisappearingPicker">
              <span data-component="DisappearingPicker">{t(option.labelKey)}</span>
              {option.seconds === seconds ? (
                <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path d="m5 12.5 4.5 4.5L19 7.5" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              ) : null}
            </button>
          ))}
        </div>
        <button type="button" className="button outline dp-done" onClick={onClose} data-component="DisappearingPicker">{t("common.done")}</button>
      </section>
    </Modal>
  );
}
