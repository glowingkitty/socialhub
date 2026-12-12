import type { ComponentProps } from "react";
import Modal from "#lib/Modal";
import "./BottomSheet.css";

type Props = Omit<ComponentProps<typeof Modal>, "animateOpening" | "onClose"> & { onClose: () => void };

export default function BottomSheet({ className, onClose, onClick, ...props }: Props) {
  return <Modal {...props} className={["bottom-sheet", className].filter(Boolean).join(" ")}
    data-bottom-sheet="" animateOpening={false} onClose={onClose}
    onClick={(event) => {
      onClick?.(event);
      if (event.defaultPrevented || event.target !== event.currentTarget) return;
      const rect = event.currentTarget.getBoundingClientRect();
      if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom)
        onClose();
    }} />;
}
