import { useRef, useState, type KeyboardEvent, type PointerEvent as ReactPointerEvent, type WheelEvent } from "react";
import { cleanCrop, cropStyle, MAX_ZOOM, type BackgroundCrop, type BackgroundShape, type CropPoint } from "#lib/profile-backgrounds";
import "./BackgroundCropEditor.css";

interface Props {
  src: string;
  crop: BackgroundCrop;
  onChange: (crop: BackgroundCrop) => void;
  /** Shown on the card preview so the readability shade can be judged. */
  name?: string;
  disabled?: boolean;
}

const LABEL: Record<BackgroundShape, string> = { header: "Profile header", card: "People card" };

/**
 * Choose the visible area of a background for both shapes it appears in: the rounded profile
 * header (wide, cut by its curve) and the square People card (with its shade and name). Drag to
 * move, the slider (or wheel, pinch, + and −) to zoom; arrow keys move it too.
 */
export default function BackgroundCropEditor({ src, crop, onChange, name, disabled = false }: Props) {
  const [natural, setNatural] = useState<{ w: number; h: number } | null>(null);
  return (
    <div className="background-crop-editor" data-component="BackgroundCropEditor">
      {(["header", "card"] as const).map((shape) => (
        <Frame key={shape} shape={shape} src={src} point={crop[shape]} natural={natural} name={name} disabled={disabled}
          onLoad={setNatural} onChange={(point) => onChange({ ...crop, [shape]: cleanCrop(point) })} />
      ))}
    </div>
  );
}

function Frame({ shape, src, point, natural, name, disabled, onLoad, onChange }: {
  shape: BackgroundShape; src: string; point: CropPoint; natural: { w: number; h: number } | null; name?: string; disabled: boolean;
  onLoad: (size: { w: number; h: number }) => void; onChange: (point: CropPoint) => void;
}) {
  const box = useRef<HTMLDivElement>(null);
  const drag = useRef<{ x: number; y: number; start: CropPoint; id: number } | null>(null);
  const pinch = useRef<Map<number, { x: number; y: number }>>(new Map());
  const pinchStart = useRef<{ distance: number; zoom: number } | null>(null);

  /** How far the picture can travel inside the box (px, at the current zoom), per axis. */
  function travel(zoom: number) {
    const el = box.current;
    if (!el || !natural) return { x: 0, y: 0 };
    const { width: W, height: H } = el.getBoundingClientRect();
    const s = Math.max(W / natural.w, H / natural.h);
    return { x: natural.w * s * zoom - W, y: natural.h * s * zoom - H };
  }
  function moveBy(dx: number, dy: number, from: CropPoint) {
    const t = travel(from.zoom);
    onChange({
      ...from,
      x: t.x > 0.5 ? from.x - dx / t.x : from.x,
      y: t.y > 0.5 ? from.y - dy / t.y : from.y,
    });
  }
  function down(event: ReactPointerEvent<HTMLDivElement>) {
    if (disabled) return;
    // Keep the gesture away from the sheet's swipe-to-close.
    event.stopPropagation();
    event.currentTarget.setPointerCapture(event.pointerId);
    pinch.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pinch.current.size === 2) {
      const [a, b] = [...pinch.current.values()];
      pinchStart.current = { distance: Math.hypot(a.x - b.x, a.y - b.y), zoom: point.zoom };
      drag.current = null;
    } else drag.current = { x: event.clientX, y: event.clientY, start: point, id: event.pointerId };
  }
  function move(event: ReactPointerEvent<HTMLDivElement>) {
    if (!pinch.current.has(event.pointerId)) return;
    pinch.current.set(event.pointerId, { x: event.clientX, y: event.clientY });
    if (pinchStart.current && pinch.current.size === 2) {
      const [a, b] = [...pinch.current.values()];
      const ratio = Math.hypot(a.x - b.x, a.y - b.y) / Math.max(1, pinchStart.current.distance);
      onChange({ ...point, zoom: pinchStart.current.zoom * ratio });
      return;
    }
    const d = drag.current;
    if (d && d.id === event.pointerId) moveBy(event.clientX - d.x, event.clientY - d.y, d.start);
  }
  function up(event: ReactPointerEvent<HTMLDivElement>) {
    pinch.current.delete(event.pointerId);
    if (pinch.current.size < 2) pinchStart.current = null;
    if (drag.current?.id === event.pointerId) drag.current = null;
  }
  function wheel(event: WheelEvent<HTMLDivElement>) {
    if (disabled || !event.ctrlKey && Math.abs(event.deltaY) < 1) return;
    onChange({ ...point, zoom: point.zoom * Math.exp(-event.deltaY / 400) });
  }
  function keys(event: KeyboardEvent<HTMLDivElement>) {
    if (disabled) return;
    const step = event.shiftKey ? 0.1 : 0.02;
    const moves: Record<string, [number, number]> = { ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step] };
    if (moves[event.key]) {
      event.preventDefault();
      const [dx, dy] = moves[event.key];
      onChange({ ...point, x: point.x + dx, y: point.y + dy });
    } else if (event.key === "+" || event.key === "=") {
      event.preventDefault();
      onChange({ ...point, zoom: point.zoom + 0.1 });
    } else if (event.key === "-" || event.key === "_") {
      event.preventDefault();
      onChange({ ...point, zoom: point.zoom - 0.1 });
    }
  }
  const percent = (v: number) => Math.round(v * 100);
  return (
    <figure className={`bce-shape ${shape}`} data-component="BackgroundCropEditor">
      <figcaption id={`bce-${shape}`} data-component="BackgroundCropEditor">{LABEL[shape]}</figcaption>
      <div
        ref={box}
        className="bce-frame"
        tabIndex={disabled ? -1 : 0}
        role="group"
        aria-labelledby={`bce-${shape}`}
        aria-describedby={`bce-${shape}-hint`}
        aria-disabled={disabled || undefined}
        data-shape={shape}
        data-x={point.x}
        data-y={point.y}
        data-zoom={point.zoom}
        onPointerDown={down}
        onPointerMove={move}
        onPointerUp={up}
        onPointerCancel={up}
        onWheel={wheel}
        onKeyDown={keys}
        data-component="BackgroundCropEditor"
      >
        <img src={src} alt="" draggable={false} style={cropStyle(point)}
          onLoad={(event) => onLoad({ w: event.currentTarget.naturalWidth, h: event.currentTarget.naturalHeight })} data-component="BackgroundCropEditor" />
        {shape === "card" ? (
          <>
            <span className="bce-shade" aria-hidden="true" data-component="BackgroundCropEditor" />
            {name ? <span className="bce-name" aria-hidden="true" data-component="BackgroundCropEditor">{name}</span> : null}
          </>
        ) : <span className="bce-portrait" aria-hidden="true" data-component="BackgroundCropEditor" />}
      </div>
      <span id={`bce-${shape}-hint`} className="sr-only">Drag or use the arrow keys to move the picture; plus and minus zoom.</span>
      <label className="bce-zoom" data-component="BackgroundCropEditor">
        <span data-component="BackgroundCropEditor">Zoom</span>
        <input type="range" min={100} max={MAX_ZOOM * 100} step={1} value={percent(point.zoom)} disabled={disabled}
          aria-label={`${LABEL[shape]} zoom`} aria-valuetext={`${percent(point.zoom)} %`}
          onChange={(event) => onChange({ ...point, zoom: Number(event.currentTarget.value) / 100 })} data-component="BackgroundCropEditor" />
      </label>
    </figure>
  );
}
