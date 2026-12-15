import { useCallback, useEffect, useRef, useState, type PointerEvent, type ReactNode } from "react";
import { correctShape, INK_COLORS, INK_WIDTH, SKETCH_WIDTHS, segmentDistance, type InkPoint, type InkStroke } from "#lib/drawing";
import { EditorIconSvg, type EditorIcon } from "./PhotoEditorIcons";
import { t } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import "./DrawingSurface.css";

type View = { x: number; y: number; scale: number };
const identity = { x: 0, y: 0, scale: 1 };

const sketchWidthKey = "socialhub.sketch.pen-width";

export function useDrawing(strokes: InkStroke[], onChange: (strokes: InkStroke[]) => void, sketch = false) {
  const [width, setWidth] = useState(() => {
    if (sketch) {
      try {
        const saved = Number(localStorage.getItem(sketchWidthKey));
        if (SKETCH_WIDTHS.some(([, value]) => value === saved)) return saved;
      } catch { /* Storage can be disabled. */ }
    }
    return INK_WIDTH;
  });
  const [color, setColor] = useState<string>(INK_COLORS[0][1]);
  const [eraser, setEraser] = useState(false);
  const [correction, setCorrection] = useState(true);
  const [past, setPast] = useState<InkStroke[][]>([]);
  const [future, setFuture] = useState<InkStroke[][]>([]);
  return {
    color, setColor, eraser, setEraser, correction, setCorrection, width, sketch,
    selectWidth(value: number) {
      setWidth(value);
      setEraser(false);
      try { localStorage.setItem(sketchWidthKey, String(value)); } catch { /* Keep the width for this editor. */ }
    },
    commit(next: InkStroke[]) { setPast([...past, strokes]); setFuture([]); onChange(next); },
    reset() { setPast([]); setFuture([]); },
    canUndo: !!past.length, canRedo: !!future.length,
    undo() {
      if (!past.length) return;
      setFuture([strokes, ...future]);
      setPast(past.slice(0, -1));
      onChange(past[past.length - 1]);
    },
    redo() {
      if (!future.length) return;
      setPast([...past, strokes]);
      setFuture(future.slice(1));
      onChange(future[0]);
    },
  };
}

type Tools = ReturnType<typeof useDrawing>;

export function DrawingTools({ tools }: { tools: Tools }) {
  function control(label: string, icon: EditorIcon, onClick: () => void, pressed?: boolean, disabled?: boolean) {
    return <button type="button" aria-label={label} title={label} aria-pressed={pressed} disabled={disabled} onClick={onClick}><EditorIconSvg name={icon} size={20} /></button>;
  }
  return <div className="drawing-tools" role="group" aria-label={t("drawing.tools")}>
    <div>
      {control(t("drawing.pen"), "draw", () => tools.setEraser(false), !tools.eraser)}
      {control(t("drawing.eraser"), "eraser", () => tools.setEraser(true), tools.eraser)}
      {control(t("drawing.undo"), "reset", tools.undo, undefined, !tools.canUndo)}
      {control(t("drawing.redo"), "rotate", tools.redo, undefined, !tools.canRedo)}
      {control(t("drawing.shapeCorrection"), "shapes", () => tools.setCorrection(!tools.correction), tools.correction)}
    </div>
    <div>
      {INK_COLORS.map(([name, value]) => <button key={value} type="button" aria-label={t(name)} title={t(name)}
        aria-pressed={tools.color === value} onClick={() => { tools.setColor(value); tools.setEraser(false); }}>
        <span style={{ backgroundColor: value }} />
      </button>)}
    </div>
    {tools.sketch && <div role="group" aria-label={t("drawing.penWidth")} className="drawing-widths">
      {SKETCH_WIDTHS.map(([name, value, diameter]) => <button key={value} type="button" aria-label={t(name)} title={t(name)}
        aria-pressed={tools.width === value} onClick={() => tools.selectWidth(value)}>
        <span style={{ width: diameter, height: diameter, backgroundColor: tools.color }} />
      </button>)}
    </div>}
  </div>;
}

interface Props {
  strokes: InkStroke[];
  tools: Tools;
  width: number;
  height: number;
  zoomable?: boolean;
  children?: ReactNode;
}

/** Points are normalized to the image. Zoom and pan affect only gesture mapping and display. */
export default function DrawingSurface({ strokes, tools, width, height, zoomable, children }: Props) {
  const stage = useRef<HTMLDivElement>(null);
  const paper = useRef<HTMLDivElement>(null);
  const viewRef = useRef(identity);
  const [view, setView] = useState(identity);
  const pinch = useRef<{ view: View; distance: number; center: InkPoint } | null>(null);
  const [zoomVisible, setZoomVisible] = useState(false);
  const zoomTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const showZoom = useCallback(() => {
    clearTimeout(zoomTimer.current);
    setZoomVisible(true);
    if (!pinch.current) zoomTimer.current = setTimeout(() => setZoomVisible(false), 1200);
  }, []);
  useEffect(() => () => clearTimeout(zoomTimer.current), []);
  const touches = useRef(new Map<number, InkPoint>());
  const active = useRef<{ id: number; type: string; width: number; points: InkPoint[]; erased: Set<number> } | null>(null);
  const [draft, setDraft] = useState<InkPoint[]>([]);
  const [erased, setErased] = useState<Set<number>>(new Set());

  // Store translation relative to the fitted paper, around the stage center.
  const zoom = useCallback((next: number, anchor: InkPoint, center = anchor, from = viewRef.current) => {
    const box = stage.current!.getBoundingClientRect();
    const base = paper.current!.getBoundingClientRect();
    const scale = Math.max(1, Math.min(5, next));
    const offset = (a: number, c: number, old: number, available: number, length: number) => {
      if (!length) return 0;
      const limit = Math.max(0, (scale - available / length) / 2);
      const origin = available / 2;
      const translated = (c - origin) / length - ((a - origin) / length - old) * scale / from.scale;
      return Math.max(-limit, Math.min(limit, translated));
    };
    const current = {
      scale, x: offset(anchor.x, center.x, from.x, box.width, base.width),
      y: offset(anchor.y, center.y, from.y, box.height, base.height),
    };
    if (tools.sketch && scale !== viewRef.current.scale) showZoom();
    viewRef.current = current;
    setView(current);
  }, [showZoom, tools.sketch]);
  const position = useCallback((event: { clientX: number; clientY: number }) => {
    const box = stage.current!.getBoundingClientRect();
    return { x: event.clientX - box.left, y: event.clientY - box.top };
  }, []);
  function fit() {
    if (tools.sketch && viewRef.current.scale !== 1) showZoom();
    viewRef.current = identity;
    setView(identity);
  }
  useEffect(() => {
    const element = stage.current;
    if (!zoomable || !element) return;
    function wheel(event: WheelEvent) {
      event.preventDefault();
      event.stopPropagation();
      const anchor = position(event);
      if (tools.sketch && !event.ctrlKey) {
        const factor = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? element!.clientHeight : 1;
        zoom(viewRef.current.scale, anchor, { x: anchor.x - event.deltaX * factor, y: anchor.y - event.deltaY * factor });
      } else {
        zoom(viewRef.current.scale * Math.exp(-event.deltaY / 400), anchor);
      }
    }
    element.addEventListener("wheel", wheel, { passive: false });
    return () => element.removeEventListener("wheel", wheel);
  }, [zoomable, tools.sketch, position, zoom]);
  useEffect(() => {
    if (!tools.sketch || !stage.current) return;
    const observer = new ResizeObserver(([entry]) => {
      const { width, height } = entry.target.getBoundingClientRect();
      zoom(viewRef.current.scale, { x: width / 2, y: height / 2 });
    });
    observer.observe(stage.current);
    return () => observer.disconnect();
  }, [tools.sketch, zoom]);
  function normalized(point: InkPoint, allowOutside = false) {
    const box = stage.current!.getBoundingClientRect(), base = paper.current!.getBoundingClientRect(), v = viewRef.current;
    const x = ((point.x - box.width / 2) / base.width - v.x) / v.scale + 0.5;
    const y = ((point.y - box.height / 2) / base.height - v.y) / v.scale + 0.5;
    if (!allowOutside && (x < 0 || x > 1 || y < 0 || y > 1)) return;
    const clamp = (n: number) => Math.round(Math.max(0, Math.min(1, n)) * 100000) / 100000;
    return { x: clamp(x), y: clamp(y) };
  }
  function touchGeometry() {
    const [a, b] = touches.current.values();
    return { distance: Math.max(1, Math.hypot(a.x - b.x, a.y - b.y)), center: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 } };
  }
  function add(raw: InkPoint) {
    const current = active.current;
    if (!current) return;
    const point = normalized(raw, true);
    if (!point) return;
    if (tools.eraser) {
      const px = (p: InkPoint) => ({ x: p.x * width, y: p.y * height });
      strokes.forEach((s, i) => {
        if (s.points.some((p, index) => segmentDistance(px(point), px(s.points[Math.max(index - 1, 0)]), px(p)) < Math.min(width, height) * (s.width / 2 + 0.025 / viewRef.current.scale))) current.erased.add(i);
      });
      setErased(new Set(current.erased));
    } else {
      const last = current.points.at(-1);
      if (current.points.length < 1024 && (!last || Math.hypot(point.x - last.x, point.y - last.y) > 0.0005)) current.points.push(point);
      setDraft([...current.points]);
    }
  }
  function clearDraft() {
    active.current = null;
    setDraft([]);
    setErased(new Set());
  }
  function down(event: PointerEvent<HTMLDivElement>) {
    if (event.button !== 0) return;
    const point = position(event);
    if (event.pointerType === "touch" && zoomable) {
      if (touches.current.size >= 2) return;
      touches.current.set(event.pointerId, point);
      event.currentTarget.setPointerCapture(event.pointerId);
      event.stopPropagation();
      if (touches.current.size === 2) {
        pinch.current = { ...touchGeometry(), view: viewRef.current };
        if (active.current?.type === "touch") clearDraft();
        return;
      }
    }
    if (active.current && !(event.pointerType === "pen" && active.current.type === "touch")) return;
    if (event.pointerType === "touch" && pinch.current) return;
    if (tools.sketch && !normalized(point)) return;
    event.stopPropagation();
    event.currentTarget.setPointerCapture(event.pointerId);
    clearDraft();
    active.current = { id: event.pointerId, type: event.pointerType, width: tools.width, points: [], erased: new Set() };
    add(point);
  }
  function move(event: PointerEvent<HTMLDivElement>) {
    if (!touches.current.has(event.pointerId) && active.current?.id !== event.pointerId) return;
    event.stopPropagation();
    const point = position(event);
    if (touches.current.has(event.pointerId)) {
      touches.current.set(event.pointerId, point);
      const start = pinch.current;
      if (touches.current.size === 2 && start) {
        const next = touchGeometry();
        zoom(start.view.scale * next.distance / start.distance, start.center, next.center, start.view);
      }
    }
    if (active.current?.id === event.pointerId) add(point);
  }
  function end(event: PointerEvent<HTMLDivElement>, save: boolean) {
    const trackedTouch = touches.current.delete(event.pointerId);
    if (trackedTouch && pinch.current && touches.current.size < 2) {
      const changed = viewRef.current.scale !== pinch.current.view.scale;
      pinch.current = null;
      if (tools.sketch && (changed || zoomVisible)) showZoom();
    }
    const current = active.current;
    if (!trackedTouch && current?.id !== event.pointerId) return;
    event.stopPropagation();
    if (current?.id !== event.pointerId) return;
    if (save) add(position(event));
    if (save && tools.eraser && current.erased.size) tools.commit(strokes.filter((_, i) => !current.erased.has(i)));
    if (save && !tools.eraser && current.points.length) {
      const box = paper.current!.getBoundingClientRect();
      const w = box.width * viewRef.current.scale, h = box.height * viewRef.current.scale;
      const points = tools.correction
        ? correctShape(current.points.map((p) => ({ x: p.x * w, y: p.y * h }))).map((p) => ({ x: p.x / w, y: p.y / h }))
        : current.points;
      tools.commit([...strokes, { color: tools.color, width: current.width, points }]);
    }
    clearDraft();
  }
  const visible = [...strokes.filter((_, i) => !erased.has(i)), ...(draft.length ? [{ color: tools.color, width: active.current?.width ?? tools.width, points: draft }] : [])];
  return <><div ref={stage} className="drawing-surface" data-sketch-zoomed={tools.sketch && view.scale > 1 ? "" : undefined} role="group" aria-label={t("drawing.canvas")} tabIndex={0} data-zoom={view.scale.toFixed(2)}
    onPointerDown={down} onPointerMove={move} onPointerUp={(event) => end(event, true)}
    onPointerCancel={(event) => end(event, false)} onLostPointerCapture={(event) => end(event, false)}
    onKeyDown={zoomable ? (event) => {
      if (event.key !== "+" && event.key !== "-" && event.key !== "0") return;
      event.preventDefault();
      const box = stage.current!.getBoundingClientRect();
      if (event.key === "0") fit();
      else zoom(viewRef.current.scale * (event.key === "+" ? 1.25 : 0.8), { x: box.width / 2, y: box.height / 2 });
    } : undefined}>
    <div ref={paper} className="drawing-paper"><div className="drawing-layer" style={{ transform: `translate(${view.x * 100}%, ${view.y * 100}%) scale(${view.scale})` }}>
      {children}
      <DrawingInk strokes={visible} width={width} height={height} />
    </div></div>
  </div>
  {tools.sketch && <button type="button" className="drawing-zoom-level" data-visible={zoomVisible}
    inert={!zoomVisible} aria-hidden={!zoomVisible} title={t("drawing.fitCanvas")} onClick={() => { fit(); stage.current?.focus({ preventScroll: true }); }}>
    {formatNumber(view.scale, { style: "percent" })}
  </button>}
  {tools.sketch && view.scale > 1 && <button type="button" className="drawing-fit" aria-label={t("drawing.fitCanvas")}
    title={t("drawing.fitCanvas")} onClick={() => { fit(); stage.current?.focus({ preventScroll: true }); }}>
    <EditorIconSvg name="fit" size={20} />
  </button>}
  </>;
}

export function DrawingInk({ strokes, width, height }: { strokes: InkStroke[]; width: number; height: number }) {
  return (
      <svg viewBox={`0 0 ${width} ${height}`} aria-hidden="true">
        {strokes.map(({ color, width: strokeWidth, points }, index) => {
          const [start] = points;
          if (!start) return null;
          const weight = strokeWidth * Math.min(width, height);
          return points.length === 1
            ? <circle key={index} cx={start.x * width} cy={start.y * height} r={weight / 2} fill={color} />
            : <polyline key={index} points={points.map((p) => `${p.x * width},${p.y * height}`).join(" ")}
                fill="none" stroke={color} strokeWidth={weight} strokeLinecap="round" strokeLinejoin="round" />;
        })}
      </svg>
  );
}
