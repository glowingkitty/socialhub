/**
 * Video in calls (docs/specs/calls.md): a plain video for a camera, and the zoomable viewer for a
 * shared screen (pinch with two fingers, the trackpad or ctrl + wheel, drag to pan when zoomed,
 * double-click or double-tap to toggle 2.5×, the + / − / fit buttons, and + / − / 0 keys).
 * Apple: `CallVideoViews.swift`.
 */
import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent, type WheelEvent } from "react";
import CallIcon from "./CallIcons";
import { t } from "#lib/i18n";

export function CallVideo({ stream, mirrored, muted = true, className, label, contain }: {
  stream: MediaStream | null;
  mirrored?: boolean;
  muted?: boolean;
  className?: string;
  label?: string;
  contain?: boolean;
}) {
  const ref = useRef<HTMLVideoElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    if (el.srcObject !== stream) el.srcObject = stream;
    if (stream) void el.play().catch(() => {});
  }, [stream]);
  return (
    <video
      ref={ref}
      className={["call-video", mirrored ? "mirrored" : "", contain ? "contain" : "", className ?? ""].filter(Boolean).join(" ")}
      autoPlay
      playsInline
      muted={muted}
      aria-label={label}
      data-component="CallVideo"
    />
  );
}

const MIN = 1;
const MAX = 5;
const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

/** A shared screen at full size, zoomable and pannable. */
export function ZoomableScreen({ stream, title }: { stream: MediaStream | null; title: string }) {
  const [zoom, setZoom] = useState({ scale: 1, x: 0, y: 0 });
  const box = useRef<HTMLDivElement>(null);
  const pointers = useRef(new Map<number, { x: number; y: number }>());
  const pinch = useRef<{ distance: number; scale: number } | null>(null);
  const lastTap = useRef(0);

  function zoomAt(scale: number, cx?: number, cy?: number) {
    setZoom((z) => {
      const next = clamp(scale, MIN, MAX);
      if (next === MIN) return { scale: 1, x: 0, y: 0 };
      const rect = box.current?.getBoundingClientRect();
      if (!rect || cx === undefined || cy === undefined) return { ...z, scale: next };
      // Keep the point under the fingers or the pointer where it is.
      const px = cx - rect.left - rect.width / 2;
      const py = cy - rect.top - rect.height / 2;
      const k = next / z.scale;
      return { scale: next, x: px - (px - z.x) * k, y: py - (py - z.y) * k };
    });
  }
  function onWheel(event: WheelEvent<HTMLDivElement>) {
    if (!event.ctrlKey && !event.metaKey && zoom.scale === 1) return;
    event.preventDefault();
    if (event.ctrlKey || event.metaKey) zoomAt(zoom.scale * Math.exp(-event.deltaY / 200), event.clientX, event.clientY);
    else setZoom((z) => ({ ...z, x: z.x - event.deltaX, y: z.y - event.deltaY }));
  }
  function onPointerDown(event: PointerEvent<HTMLDivElement>) {
    event.currentTarget.setPointerCapture(event.pointerId);
    pointers.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pointers.current.size === 2) {
      const [a, b] = [...pointers.current.values()];
      pinch.current = { distance: Math.hypot(a.x - b.x, a.y - b.y), scale: zoom.scale };
    }
    const now = Date.now();
    if (pointers.current.size === 1 && now - lastTap.current < 300) zoomAt(zoom.scale > 1 ? 1 : 2.5, event.clientX, event.clientY);
    lastTap.current = now;
  }
  function onPointerMove(event: PointerEvent<HTMLDivElement>) {
    const prev = pointers.current.get(event.pointerId);
    if (!prev) return;
    pointers.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pointers.current.size === 2 && pinch.current) {
      const [a, b] = [...pointers.current.values()];
      zoomAt(pinch.current.scale * (Math.hypot(a.x - b.x, a.y - b.y) / pinch.current.distance), (a.x + b.x) / 2, (a.y + b.y) / 2);
    } else if (pointers.current.size === 1 && zoom.scale > 1) {
      setZoom((z) => ({ ...z, x: z.x + event.clientX - prev.x, y: z.y + event.clientY - prev.y }));
    }
  }
  function onPointerUp(event: PointerEvent<HTMLDivElement>) {
    pointers.current.delete(event.pointerId);
    if (pointers.current.size < 2) pinch.current = null;
  }
  function onKey(event: KeyboardEvent<HTMLDivElement>) {
    if (event.key === "+" || event.key === "=") zoomAt(zoom.scale * 1.5);
    else if (event.key === "-") zoomAt(zoom.scale / 1.5);
    else if (event.key === "0") zoomAt(1);
    else return;
    event.preventDefault();
  }
  return (
    <div className="call-screen-share" data-component="CallVideo">
      <div
        ref={box}
        className="call-zoom"
        role="img"
        tabIndex={0}
        aria-label={t("calls.a11ySharedScreen", { name: title, percent: Math.round(zoom.scale * 100) })}
        onWheel={onWheel}
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={onPointerUp}
        onPointerCancel={onPointerUp}
        onKeyDown={onKey}
        data-scale={zoom.scale.toFixed(2)}
      >
        <div className="call-zoom-content" style={{ transform: `translate(${zoom.x}px, ${zoom.y}px) scale(${zoom.scale})` }}>
          <CallVideo stream={stream} contain label="" />
        </div>
      </div>
      <div className="call-zoom-buttons" role="group" aria-label={t("calls.a11yZoom")}>
        <button type="button" onClick={() => zoomAt(zoom.scale * 1.5)} aria-label={t("calls.a11yZoomIn")} disabled={zoom.scale >= MAX}><CallIcon name="plus" size={18} /></button>
        <button type="button" onClick={() => zoomAt(zoom.scale / 1.5)} aria-label={t("calls.a11yZoomOut")} disabled={zoom.scale <= MIN}><CallIcon name="minus" size={18} /></button>
        <button type="button" onClick={() => zoomAt(1)} aria-label={t("calls.a11yZoomFit")} disabled={zoom.scale === 1}><CallIcon name="fit" size={18} /></button>
      </div>
    </div>
  );
}
