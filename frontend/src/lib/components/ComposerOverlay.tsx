import { useEffect, useRef, useState, type Ref } from "react";
import { t } from "#lib/i18n";
import Modal from "#lib/Modal";
import RoundButton from "./RoundButton";
import "./ComposerOverlay.css";

/**
 * Refined design (boards "Plus button motion"): the post box comes in from the top over the dimmed
 * page. A press beside it, Escape and the close button send it back up; `onClose` follows once it
 * is gone. The box itself is the page's one PostComposer, moved into `ref`, so a draft stays.
 */
export default function ComposerOverlay({ ref, onClose }: { ref: Ref<HTMLDivElement>; onClose: () => void }) {
  const panel = useRef<HTMLDivElement>(null);
  const [closing, setClosing] = useState(false);
  const done = useRef(onClose);
  done.current = onClose;
  useEffect(() => {
    if (!closing) return;
    let current = true;
    const motion = panel.current?.getAnimations() ?? [];
    void Promise.allSettled(motion.map(({ finished }) => finished)).then(() => { if (current) done.current(); });
    return () => { current = false; };
  }, [closing]);
  const close = () => setClosing(true);
  return <Modal aria-label={t("a11y.createPost")} className="composer-overlay" data-component="ComposerOverlay"
    data-closing={closing || undefined} animateOpening={false} onClose={close}
    onClick={(event) => { if (event.target === event.currentTarget) close(); }}>
    <div ref={panel} className="composer-overlay-panel">
      <div ref={ref} />
      <RoundButton icon="x" label={t("a11y.closeNewItem")} onClick={close} />
    </div>
  </Modal>;
}
