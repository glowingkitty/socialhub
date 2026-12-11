import { useRef, useState, type PointerEvent, type ReactNode } from "react";
import { correctShape, INK_COLORS, INK_WIDTH, segmentDistance, type InkPoint, type InkStroke } from "#lib/drawing";
import { EditorIconSvg, type EditorIcon } from "./PhotoEditorIcons";
import { t } from "#lib/i18n";
import "./DrawingSurface.css";

type View = { x: number; y: number; scale: number };
const identity = { x: 0, y: 0, scale: 1 };

export function useDrawing(strokes: InkStroke[], onChange: (strokes: InkStroke[]) => void) {
  const [color, setColor] = useState<string>(INK_COLORS[0][1]);
  const [eraser, setEraser] = useState(false);
  const [correction, setCorrection] = useState(true);
  const [past, setPast] = useState<InkStroke[][]>([]);
  const [future, setFuture] = useState<InkStroke[][]>([]);
  return {
    color, setColor, eraser, setEraser, correction, setCorrection,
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
  const viewRef = useRef(identity);
  const [view, setView] = useState(identity);
  const pointers = useRef(new Map<number, InkPoint>());
  const pinch = useRef<{ view: View; distance: number; center: InkPoint } | null>(null);
  const active = useRef<{ id: number; points: InkPoint[]; erased: Set<number> } | null>(null);
  const [draft, setDraft] = useState<InkPoint[]>([]);
  const [erased, setErased] = useState<Set<number>>(new Set());

  function zoom(next: number, anchor: InkPoint, center = anchor, from = viewRef.current) {
    const box = stage.current!.getBoundingClientRect();
    const scale = Math.max(1, Math.min(5, next));
    const offset = (a: number, c: number, old: number, length: number) =>
      Math.max(length * (1 - scale), Math.min(0, c - (a - old) * scale / from.scale));
    const current = { scale, x: offset(anchor.x, center.x, from.x, box.width), y: offset(anchor.y, center.y, from.y, box.height) };
    viewRef.current = current;
    setView(current);
  }
  function position(event: { clientX: number; clientY: number }) {
    const box = stage.current!.getBoundingClientRect();
    return { x: event.clientX - box.left, y: event.clientY - box.top };
  }
  function normalized(point: InkPoint) {
    const box = stage.current!.getBoundingClientRect(), v = viewRef.current;
    const clamp = (n: number) => Math.round(Math.max(0, Math.min(1, n)) * 100000) / 100000;
    return { x: clamp((point.x - v.x) / (box.width * v.scale)), y: clamp((point.y - v.y) / (box.height * v.scale)) };
  }
  function touchGeometry() {
    const [a, b] = pointers.current.values();
    return { distance: Math.max(1, Math.hypot(a.x - b.x, a.y - b.y)), center: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 } };
  }
  function add(raw: InkPoint) {
    const current = active.current;
    if (!current) return;
    const point = normalized(raw);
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
  function down(event: PointerEvent<HTMLDivElement>) {
    if (event.button !== 0 || pointers.current.size >= 2 || (pointers.current.size && (!zoomable || event.pointerType !== "touch"))) return;
    event.stopPropagation();
    event.currentTarget.setPointerCapture(event.pointerId);
    const point = position(event);
    pointers.current.set(event.pointerId, point);
    if (pointers.current.size === 1) {
      active.current = { id: event.pointerId, points: [], erased: new Set() };
      add(point);
    } else if (pointers.current.size === 2) {
      pinch.current = { ...touchGeometry(), view: viewRef.current };
      active.current = null;
      setDraft([]);
      setErased(new Set());
    }
  }
  function move(event: PointerEvent<HTMLDivElement>) {
    if (!pointers.current.has(event.pointerId)) return;
    event.stopPropagation();
    const point = position(event);
    pointers.current.set(event.pointerId, point);
    if (pointers.current.size === 2 && pinch.current) {
      const next = touchGeometry(), start = pinch.current;
      zoom(start.view.scale * next.distance / start.distance, start.center, next.center, start.view);
    } else if (active.current?.id === event.pointerId) add(point);
  }
  function end(event: PointerEvent<HTMLDivElement>, save: boolean) {
    if (!pointers.current.delete(event.pointerId)) return;
    event.stopPropagation();
    if (pointers.current.size < 2) pinch.current = null;
    const current = active.current;
    if (current?.id !== event.pointerId) return;
    if (save) add(position(event));
    if (save && tools.eraser && current.erased.size) tools.commit(strokes.filter((_, i) => !current.erased.has(i)));
    if (save && !tools.eraser && current.points.length) {
      const box = stage.current!.getBoundingClientRect();
      const w = box.width * viewRef.current.scale, h = box.height * viewRef.current.scale;
      const points = tools.correction
        ? correctShape(current.points.map((p) => ({ x: p.x * w, y: p.y * h }))).map((p) => ({ x: p.x / w, y: p.y / h }))
        : current.points;
      tools.commit([...strokes, { color: tools.color, width: INK_WIDTH, points }]);
    }
    active.current = null;
    setDraft([]);
    setErased(new Set());
  }
  const visible = [...strokes.filter((_, i) => !erased.has(i)), ...(draft.length ? [{ color: tools.color, width: INK_WIDTH, points: draft }] : [])];
  return <div ref={stage} className="drawing-surface" role="group" aria-label={t("drawing.canvas")} tabIndex={0} data-zoom={view.scale.toFixed(2)}
    onPointerDown={down} onPointerMove={move} onPointerUp={(event) => end(event, true)}
    onPointerCancel={(event) => end(event, false)} onLostPointerCapture={(event) => end(event, false)}
    onWheel={zoomable ? (event) => {
      event.stopPropagation();
      zoom(viewRef.current.scale * Math.exp(-event.deltaY / 400), position(event));
    } : undefined}
    onKeyDown={zoomable ? (event) => {
      if (event.key !== "+" && event.key !== "-" && event.key !== "0") return;
      event.preventDefault();
      const box = stage.current!.getBoundingClientRect();
      zoom(event.key === "0" ? 1 : viewRef.current.scale * (event.key === "+" ? 1.25 : 0.8), { x: box.width / 2, y: box.height / 2 });
    } : undefined}>
    <div className="drawing-layer" style={{ transform: `translate(${view.x}px, ${view.y}px) scale(${view.scale})` }}>
      {children}
      <DrawingInk strokes={visible} width={width} height={height} />
    </div>
  </div>;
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
