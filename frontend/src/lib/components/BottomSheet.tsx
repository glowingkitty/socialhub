import { useId, useLayoutEffect, useRef, type ComponentProps, type CSSProperties, type ReactNode } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import "./BottomSheet.css";

type Props = Omit<ComponentProps<typeof Modal>, "animateOpening" | "onClose"> & {
  onClose: () => void;
  heading?: ReactNode;
  closeDisabled?: boolean;
  footer?: ReactNode;
  /** Multi-step sheets: a back button before the heading. */
  onBack?: () => void;
  backLabel?: string;
  backDisabled?: boolean;
  closeLabel?: string;
  /** Refined design: the picture on top, whose colour `tint` flows down behind the content. */
  picture?: ReactNode;
  tint?: string;
  /** Refined design: a small line under the title. */
  note?: ReactNode;
};

export default function BottomSheet({ className, heading, closeDisabled, footer, onBack, backLabel, backDisabled, closeLabel, picture, tint, note, children, onClose, onClick, style, ...props }: Props) {
  const headingId = useId();
  const drag = useRef<number | null>(null);
  const handle = useRef<HTMLButtonElement>(null);
  // showModal() focuses the first control, the drag handle, which then shows a focus ring as the
  // sheet opens. Start on the sheet itself (named by its heading); Tab still reaches the handle.
  useLayoutEffect(() => {
    const dialog = handle.current?.closest("dialog");
    if (dialog && (document.activeElement === handle.current || document.activeElement?.closest(".bottom-sheet-picture"))) dialog.focus({ preventScroll: true });
  }, []);
  return <Modal {...props} style={tint ? { ...style, "--sheet-tint": tint } as CSSProperties : style} data-tinted={(REFINED && !!tint) || undefined} data-picture={(REFINED && !!picture) || undefined} className={["bottom-sheet", className].filter(Boolean).join(" ")}
    aria-labelledby={heading ? headingId : props["aria-labelledby"]}
    tabIndex={-1} data-bottom-sheet="" data-sheet-heading={heading ? "" : undefined} animateOpening={false} onClose={() => { if (!closeDisabled) onClose(); }}
    onClick={(event) => {
      onClick?.(event);
      if (event.defaultPrevented || event.target !== event.currentTarget) return;
      const rect = event.currentTarget.getBoundingClientRect();
      if (!closeDisabled && (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom))
        onClose();
    }}>
    {REFINED && picture ? <div className="bottom-sheet-picture">{picture}</div> : null}
    {heading && <header className="bottom-sheet-header">
      <button ref={handle} className="bottom-sheet-handle" type="button" aria-hidden tabIndex={-1}
        onClick={(event) => { if (event.detail === 0 && !closeDisabled) onClose(); }}
        onPointerDown={(event) => {
          drag.current = event.clientY;
          event.currentTarget.setPointerCapture(event.pointerId);
        }} onPointerUp={(event) => {
          if (drag.current !== null && event.clientY - drag.current > 40 && !closeDisabled) onClose();
          drag.current = null;
        }} onPointerCancel={() => { drag.current = null; }}
      />
      <div className="bottom-sheet-title">
        {onBack && <button type="button" className="bottom-sheet-close" disabled={backDisabled} aria-label={backLabel} onClick={onBack}>{REFINED ? <Lucide name="chevron-left" size={22} stroke={2.6} /> : "‹"}</button>}
        <h2 id={headingId}>{heading}</h2>
        {REFINED && note ? <p className="bottom-sheet-note">{note}</p> : null}
      </div>
      {REFINED ? <RoundButton icon="x" label={closeLabel ?? t("common.close")} iconSize={20} className="bottom-sheet-x" disabled={closeDisabled} onClick={onClose} />
      : <button type="button" className="bottom-sheet-close" disabled={closeDisabled} aria-label={closeLabel ?? t("common.close")}
        onClick={onClose}>×</button>}
    </header>}
    {heading ? <div className="bottom-sheet-content">{children}</div> : children}
    {footer && <footer className="bottom-sheet-footer">{footer}</footer>}
  </Modal>;
}
