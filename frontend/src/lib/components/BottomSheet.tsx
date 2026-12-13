import { useId, useLayoutEffect, useRef, useState, type ComponentProps, type ReactNode } from "react";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import "./BottomSheet.css";

type Props = Omit<ComponentProps<typeof Modal>, "animateOpening" | "onClose"> & {
  onClose: () => void;
  heading?: string;
  detents?: boolean;
  closeDisabled?: boolean;
  footer?: ReactNode;
};

export default function BottomSheet({ className, heading, detents, closeDisabled, footer, children, onClose, onClick, ...props }: Props) {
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
      {detents && <button ref={handle} className="bottom-sheet-handle" type="button"
        aria-label={t(large ? "a11y.collapseSheet" : "a11y.expandSheet")} aria-pressed={large}
        onClick={(event) => { if (event.detail === 0) setLarge(!large); }}
        onPointerDown={(event) => {
          drag.current = event.clientY;
          event.currentTarget.setPointerCapture(event.pointerId);
        }} onPointerUp={(event) => {
          if (drag.current !== null && Math.abs(event.clientY - drag.current) > 40) setLarge(event.clientY < drag.current);
          else if (drag.current !== null) setLarge(!large);
          drag.current = null;
        }} onPointerCancel={() => { drag.current = null; }}
      />}
      <h2 id={headingId}>{heading}</h2>
      <button type="button" className="bottom-sheet-close" disabled={closeDisabled} aria-label={t("common.close")}
        onClick={onClose}>×</button>
    </header>}
    {heading ? <div className="bottom-sheet-content">{children}</div> : children}
    {footer && <footer className="bottom-sheet-footer">{footer}</footer>}
  </Modal>;
}
