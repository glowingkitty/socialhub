import { useId, useLayoutEffect, useRef, useState, type ComponentProps, type ReactNode } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import "./BottomSheet.css";

type Props = Omit<ComponentProps<typeof Modal>, "animateOpening" | "onClose"> & {
  onClose: () => void;
  heading?: string;
  detents?: boolean;
  dragToDismiss?: boolean;
  closeDisabled?: boolean;
  footer?: ReactNode;
  /** Multi-step sheets: a back button before the heading. */
  onBack?: () => void;
  backLabel?: string;
  backDisabled?: boolean;
  closeLabel?: string;
};

export default function BottomSheet({ className, heading, detents, dragToDismiss, closeDisabled, footer, onBack, backLabel, backDisabled, closeLabel, children, onClose, onClick, ...props }: Props) {
  const headingId = useId();
  const [large, setLarge] = useState(false);
  const drag = useRef<number | null>(null);
  const handle = useRef<HTMLButtonElement>(null);
  // showModal() focuses the first control, the drag handle, which then shows a focus ring as the
  // sheet opens. Start on the sheet itself (named by its heading); Tab still reaches the handle.
  useLayoutEffect(() => {
    const dialog = handle.current?.closest("dialog");
    if (dialog && document.activeElement === handle.current) dialog.focus({ preventScroll: true });
  }, []);
  return <Modal {...props} className={["bottom-sheet", className].filter(Boolean).join(" ")}
    aria-labelledby={heading ? headingId : props["aria-labelledby"]}
    tabIndex={-1} data-bottom-sheet="" data-detent={detents ? (large ? "large" : "medium") : undefined}
    data-sheet-heading={heading ? "" : undefined} animateOpening={false} onClose={() => { if (!closeDisabled) onClose(); }}
    onClick={(event) => {
      onClick?.(event);
      if (event.defaultPrevented || event.target !== event.currentTarget) return;
      const rect = event.currentTarget.getBoundingClientRect();
      if (!closeDisabled && (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom))
        onClose();
    }}>
    {heading && <header className="bottom-sheet-header">
      {(detents || dragToDismiss) && <button ref={handle} className="bottom-sheet-handle" type="button"
        aria-label={detents ? t(large ? "a11y.collapseSheet" : "a11y.expandSheet") : undefined}
        aria-hidden={!detents || undefined} tabIndex={detents ? undefined : -1}
        aria-pressed={detents ? large : undefined}
        onClick={(event) => { if (event.detail === 0) {
          if (detents) setLarge(!large);
          else if (!closeDisabled) onClose();
        } }}
        onPointerDown={(event) => {
          drag.current = event.clientY;
          event.currentTarget.setPointerCapture(event.pointerId);
        }} onPointerUp={(event) => {
          if (drag.current === null) return;
          const distance = event.clientY - drag.current;
          if (dragToDismiss && distance > 40 && !large && !closeDisabled) onClose();
          else if (detents) setLarge(Math.abs(distance) > 40 ? distance < 0 : !large);
          drag.current = null;
        }} onPointerCancel={() => { drag.current = null; }}
      />}
      <div className="bottom-sheet-title">
        {onBack && <button type="button" className="bottom-sheet-close" disabled={backDisabled} aria-label={backLabel} onClick={onBack}>‹</button>}
        <h2 id={headingId}>{heading}</h2>
      </div>
      <button type="button" className="bottom-sheet-close" disabled={closeDisabled} aria-label={closeLabel ?? t("common.close")}
        onClick={onClose}>×</button>
    </header>}
    {heading ? <div className="bottom-sheet-content">{children}</div> : children}
    {footer && <footer className="bottom-sheet-footer">{footer}</footer>}
  </Modal>;
}
