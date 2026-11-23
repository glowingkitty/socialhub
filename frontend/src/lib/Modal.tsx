import { useLayoutEffect, useRef, type ComponentProps } from "react";
import { reducedMotion } from "./motion";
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
    if (animateOpening && !reducedMotion())
      node.animate(
        [
          { opacity: 0, transform: "translateY(8px) scale(.985)" },
          { opacity: 1, transform: "translateY(0) scale(1)" },
        ],
        { duration: 140, easing: "cubic-bezier(.215,.61,.355,1)" },
      );
    return () => node.close();
  }, []);
  return (
    <dialog
      {...props}
      ref={ref}
      onClose={onClose}
      onCancel={(event) => {
        event.preventDefault();
        onClose?.(event);
      }}
    >
      {children}
    </dialog>
  );
}
