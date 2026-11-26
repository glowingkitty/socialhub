import { useEffect, useRef, type ComponentProps, type PointerEvent } from "react";

type Point = { x: number; y: number };
type Props = Omit<ComponentProps<"button">, "onClick"> & {
  onOpen: () => void;
  pinchEnabled?: boolean;
};

export default function MediaThumbnail({ onOpen, pinchEnabled = true, ...props }: Props) {
  const button = useRef<HTMLButtonElement>(null);
  const touches = useRef(new Map<number, Point>());
  const startDistance = useRef(0);

  useEffect(() => {
    const node = button.current;
    if (!pinchEnabled || !node) return;

    const open = () => {
      node.focus({ preventScroll: true });
      node.click();
    };
    const wheel = (event: WheelEvent) => {
      if (!event.ctrlKey || !event.deltaY) return;
      event.preventDefault();
      open();
    };
    const gestureStart = (event: Event) => event.preventDefault();
    const gestureChange = (event: Event) => {
      event.preventDefault();
      const scale = (event as Event & { scale: number }).scale;
      if (!touches.current.size && Math.abs(scale - 1) >= 0.08) open();
    };
    node.addEventListener("wheel", wheel, { passive: false });
    node.addEventListener("gesturestart", gestureStart);
    node.addEventListener("gesturechange", gestureChange);
    return () => {
      node.removeEventListener("wheel", wheel);
      node.removeEventListener("gesturestart", gestureStart);
      node.removeEventListener("gesturechange", gestureChange);
    };
  }, [pinchEnabled]);

  function distance() {
    const [first, second] = touches.current.values();
    return Math.hypot(first!.x - second!.x, first!.y - second!.y);
  }

  function begin(event: PointerEvent<HTMLButtonElement>) {
    if (!pinchEnabled || event.pointerType !== "touch") return;
    touches.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (touches.current.size === 2) startDistance.current = distance();
  }

  function move(event: PointerEvent<HTMLButtonElement>) {
    if (!touches.current.has(event.pointerId)) return;
    touches.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (touches.current.size !== 2 || !startDistance.current) return;
    if (Math.abs(distance() - startDistance.current) < 12) return;

    startDistance.current = 0;
    event.currentTarget.focus({ preventScroll: true });
    onOpen();
  }

  function finish(event: PointerEvent<HTMLButtonElement>) {
    touches.current.delete(event.pointerId);
    startDistance.current = 0;
  }

  return <button type="button" {...props} ref={button} onClick={onOpen}
    onPointerDown={begin} onPointerMove={move} onPointerUp={finish} onPointerCancel={finish} />;
}
