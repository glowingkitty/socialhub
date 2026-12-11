import { useEffect, useRef, type MouseEvent, type PointerEvent } from "react";

export function useScheduleHold(enabled: boolean, open: () => void) {
  const press = useRef<{ id: number; x: number; y: number; timer: number } | null>(null);
  const held = useRef(false);

  function stop() {
    if (press.current) window.clearTimeout(press.current.timer);
    press.current = null;
  }

  useEffect(() => stop, [enabled]);

  return {
    onPointerDown(event: PointerEvent<HTMLButtonElement>) {
      if (event.button !== 0 || !event.isPrimary) return;
      held.current = false;
      if (!enabled) return;
      stop();
      press.current = {
        id: event.pointerId, x: event.clientX, y: event.clientY,
        timer: window.setTimeout(() => {
          held.current = true;
          stop();
          open();
        }, 500),
      };
      event.currentTarget.setPointerCapture(event.pointerId);
    },
    onPointerMove(event: PointerEvent<HTMLButtonElement>) {
      const current = press.current;
      if (current?.id === event.pointerId && Math.hypot(event.clientX - current.x, event.clientY - current.y) > 10) stop();
    },
    onPointerUp: stop,
    onPointerCancel: stop,
    onLostPointerCapture: stop,
    onContextMenu(event: MouseEvent<HTMLButtonElement>) {
      if (enabled) event.preventDefault();
    },
    onClick(event: MouseEvent<HTMLButtonElement>) {
      if (held.current && event.detail !== 0) {
        event.preventDefault();
        event.stopPropagation();
      }
      held.current = false;
    },
  };
}
