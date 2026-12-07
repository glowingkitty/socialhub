import { useLayoutEffect, useRef, type ComponentProps } from "react";
import { reducedMotion } from "./motion";

/** Open modal dialogs: while any is open the page behind does not scroll (overlays.css). */
let openModals = 0;
function lockPage(open: boolean) {
  const root = document.documentElement;
  // Keep the scrollbar's space only if the page had a scrollbar: a gutter added to a page without
  // one would narrow it and push centred sheets off centre (overlays.css).
  if (open && !openModals && innerWidth > root.clientWidth) root.dataset.modalGutter = "";
  openModals = Math.max(0, openModals + (open ? 1 : -1));
  if (openModals) root.dataset.modalOpen = "";
  else {
    delete root.dataset.modalOpen;
    delete root.dataset.modalGutter;
  }
}
export default function Modal({
  children,
  onClose,
  animateOpening = true,
  ...props
}: ComponentProps<"dialog"> & { animateOpening?: boolean }) {
  const ref = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const node = ref.current!;
    node.showModal();
    lockPage(true);
    if (animateOpening && !reducedMotion())
      node.animate(
        [
          { opacity: 0, transform: "translateY(8px) scale(.985)" },
          { opacity: 1, transform: "translateY(0) scale(1)" },
        ],
        { duration: 140, easing: "cubic-bezier(.215,.61,.355,1)" },
      );
    return () => {
      node.close();
      lockPage(false);
    };
  }, []);
  return (
    <dialog
      {...props}
      ref={ref}
      // A nested dialog's close/cancel reaches this one through the React tree: only its own
      // events close it (Escape in "Who can see this post" keeps the post sheet open).
      onClose={(event) => {
        if (event.target === event.currentTarget) onClose?.(event);
      }}
      onCancel={(event) => {
        if (event.target !== event.currentTarget) return;
        event.preventDefault();
        onClose?.(event);
      }}
    >
      {children}
    </dialog>
  );
}
