/**
 * A guest reached a real limit: the free way first, then Plus (Guest and Plus). One look for all of
 * them; the words and numbers come from where the limit is. Native: LimitSheet.swift.
 */
import { createPortal } from "react-dom";
import { t, useLanguage } from "#lib/i18n";
import type { LucideName } from "#lib/design/generated/lucide";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import Lucide from "./Lucide";
import "./KeepSafeSheet.css";
import "./LimitSheet.css";

interface Way { icon: LucideName; title: string; note: string }
export interface LimitSheetProps {
  title: string;
  note: string;
  /** What works without paying; it really has to. Missing when nothing does. */
  free?: Way & { onSelect: () => void };
  plus: Way;
  /** "€3 a month, stop any time". */
  price: string;
  /** "Not now" unless the limit has better words. */
  leave?: string;
  busy?: boolean;
  error?: string | null;
  onPlus: () => void;
  onClose: () => void;
}

export default function LimitSheet({ title, note, free, plus, price, leave, busy, error, onPlus, onClose }: LimitSheetProps) {
  useLanguage();
  const text = (way: Way) => <><span className="limit-icon" aria-hidden="true"><Lucide name={way.icon} size={22} /></span><span><strong>{way.title}</strong><small>{way.note}</small></span></>;
  // Beside the sheet it opens over, not in it: otherwise that one's styles reach this one.
  return createPortal(<BottomSheet className="keep-safe limit-sheet" heading={title} note={note} tint="#6b3a28" closeDisabled={busy} onClose={onClose} data-component="LimitSheet"
    footer={<div className="keep-safe-actions">
      {free ? <button type="button" className="limit-way" disabled={busy} onClick={free.onSelect}>{text(free)}<Lucide name="chevron-right" size={20} /></button> : null}
      <div className="limit-way">{text(plus)}</div>
      {error ? <p role="alert">{error}</p> : null}
      <MainButton icon="sparkles" label={t("billing.plusSignUp")} disabled={busy} onClick={onPlus} />
      <p>{price}</p>
      <button type="button" className="keep-safe-later" disabled={busy} onClick={onClose}>{leave ?? t("onboarding.notNow")}</button>
    </div>} />, document.body);
}
