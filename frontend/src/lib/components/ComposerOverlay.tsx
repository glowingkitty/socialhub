import { useEffect, useRef, type Ref } from "react";
import { t } from "#lib/i18n";
import Modal from "#lib/Modal";
import "./ComposerOverlay.css";

/**
 * Refined design (boards "Plus button motion"): the post box comes in from the top over the dimmed
 * page. A press beside it and Escape ask to close (`onClose`), like the box's own close button; with
 * `closing` it goes back up and `onClosed` follows once it is gone. The box itself is the page's one
 * PostComposer, moved into `ref`, so a draft stays.
 */
export default function ComposerOverlay({ ref, closing, onClose, onClosed }: { ref: Ref<HTMLDivElement>; closing: boolean; onClose: () => void; onClosed: () => void }) {
  const panel = useRef<HTMLDivElement>(null);
  const done = useRef(onClosed);
  done.current = onClosed;
  useEffect(() => {
    if (!closing) return;
    let current = true;
    const motion = panel.current?.getAnimations() ?? [];
    void Promise.allSettled(motion.map(({ finished }) => finished)).then(() => { if (current) done.current(); });
    return () => { current = false; };
  }, [closing]);
  return <Modal aria-label={t("a11y.createPost")} className="composer-overlay" data-component="ComposerOverlay"
    data-closing={closing || undefined} animateOpening={false} onClose={onClose}
    onClick={(event) => { if (event.target === event.currentTarget) onClose(); }}>
    <div ref={panel} className="composer-overlay-panel">
      <div ref={ref} />
    </div>
  </Modal>;
}
