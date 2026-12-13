import { useId, useLayoutEffect, useState, type KeyboardEvent } from "react";
import { CROP_ASPECT, cropInk, cropRect, cropLayout, HEADER_CURVE, MAX_ZOOM, profileViewport, profileCropPoint, type CropPoint, type CropShape } from "#lib/profile-crop";
import { cropImageTransform, useCropViewport } from "#lib/use-crop-viewport";
import { FULL_CROP } from "#lib/photo-edit";
import DrawingSurface, { DrawingInk, DrawingTools, useDrawing } from "./DrawingSurface";
import type { InkStroke } from "#lib/drawing";
import { EditorIconSvg } from "./PhotoEditorIcons";
import { t, useLanguage } from "#lib/i18n";
import "./ProfileCropEditor.css";

interface Props {
  src: string;
  /** "picture": a square with the avatar's circle inside; "header": the profile header's wide shape and its curve. */
  shape: CropShape;
  point: CropPoint;
  onChange: (point: CropPoint) => void;
  /** The group's accessible name (what is being cropped). */
  label: string;
  /** The picture's text alternative. */
  alt: string;
  disabled?: boolean;
  className?: string;
  annotation?: { strokes: InkStroke[]; onChange: (strokes: InkStroke[]) => void };
}

const PAD = 0.08;

/**
 * The crop editor for profile pictures and backgrounds (docs/specs/profile-images.md "Crop
 * before upload"; Apple `ProfileCropEditor` in ProfileCropViews.swift). The whole picture is
 * shown; the crop frame (a square for a picture, the profile header's wide shape for a
 * background) stays in the middle and everything outside it is dimmed: only what is inside the
 * frame is prepared and uploaded. Inside, the avatar's circle (picture) or the header's curved
 * bottom edge (background) is outlined, with the corners that never show dimmed lighter.
 * Drag to move, pinch, the wheel, the slider or + and − to zoom; the arrow keys move it.
 */
export default function ProfileCropEditor({ src, shape, point, onChange, label, alt, disabled = false, className = "", annotation }: Props) {
  useLanguage();
  const [drawing, setDrawing] = useState(false);
  const [natural, setNatural] = useState<{ width: number; height: number } | null>(null);
  const [size, setSize] = useState({ width: 0, height: 0 });
  const aspect = CROP_ASPECT[shape];

  // The frame: the largest rectangle of the crop's aspect inside the stage, with a margin.
  const room = { width: size.width * (1 - 2 * PAD), height: size.height * (1 - 2 * PAD) };
  const frameWidth = Math.max(0, Math.min(room.width, room.height * aspect));
  const frame = { width: frameWidth, height: frameWidth / aspect, left: (size.width - frameWidth) / 2, top: (size.height - frameWidth / aspect) / 2 };
  const layout = natural && frame.width > 0 ? cropLayout(natural, frame, point) : null;
  const rectInImage = natural && cropRect(natural.width, natural.height, aspect, point);
  const drawingEnabled = drawing && !!annotation && !disabled;
  const crop = natural ? profileViewport(natural.width, natural.height, aspect, point) : FULL_CROP;
  const viewport = useCropViewport(crop, !!natural && !disabled && !drawingEnabled,
    (next) => onChange(profileCropPoint(next, point)));
  const visual = viewport.visual;
  const inkRect = natural && { x: visual.x * natural.width, y: visual.y * natural.height,
    width: visual.width * natural.width, height: visual.height * natural.height };
  const projected = annotation && natural && inkRect ? cropInk(annotation.strokes, natural.width, natural.height, inkRect) : [];
  const tools = useDrawing(projected, (strokes) => {
    if (natural && rectInImage) annotation?.onChange(cropInk(strokes, natural.width, natural.height, rectInImage, true));
  });
  useLayoutEffect(() => {
    const el = viewport.stage.current;
    if (!el) return;
    const measure = () => setSize({ width: el.clientWidth, height: el.clientHeight });
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  function keys(event: KeyboardEvent<HTMLDivElement>) {
    if (disabled || drawingEnabled) return;
    const step = event.shiftKey ? 0.1 : 0.02;
    const moves: Record<string, [number, number]> = { ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step] };
    if (moves[event.key]) {
      event.preventDefault();
      event.stopPropagation();
      const [dx, dy] = moves[event.key];
      onChange({ ...point, x: Math.max(0, Math.min(1, point.x + dx)), y: Math.max(0, Math.min(1, point.y + dy)) });
    } else if (event.key === "+" || event.key === "=") {
      event.preventDefault();
      viewport.zoom((point.zoom + 0.1) / point.zoom);
    } else if (event.key === "-" || event.key === "_") {
      event.preventDefault();
      viewport.zoom((point.zoom - 0.1) / point.zoom);
    }
  }

  const { width: W, height: H } = size;
  const f = frame;
  const rect = (x: number, y: number, w: number, h: number) => `M${x} ${y}h${w}v${h}h${-w}Z`;
  const ellipse = (cx: number, cy: number, rx: number, ry: number) =>
    `M${cx - rx} ${cy}a${rx} ${ry} 0 1 0 ${2 * rx} 0a${rx} ${ry} 0 1 0 ${-2 * rx} 0Z`;
  // The inner shape: the avatar's circle, or the header's visible area under its curve.
  const inner = shape === "picture"
    ? { cx: f.left + f.width / 2, cy: f.top + f.height / 2, rx: f.width / 2, ry: f.height / 2 }
    : { cx: f.left + f.width * HEADER_CURVE.cx, cy: f.top + f.height * HEADER_CURVE.cy, rx: f.width * HEADER_CURVE.rx, ry: f.height * HEADER_CURVE.ry };
  const percent = (v: number) => Math.round(v * 100);
  const uid = useId().replace(/[^a-zA-Z0-9_-]/g, "");
  const hintId = `pce-hint-${uid}`;
  const clip = `pce-frame-${uid}`;
  return (
    <div className={["profile-crop-editor", shape, className].filter(Boolean).join(" ")} data-component="ProfileCropEditor">
      <div
        ref={viewport.stage}
        className="pce-stage"
        tabIndex={disabled ? -1 : 0}
        role="group"
        aria-label={label}
        aria-describedby={hintId}
        aria-disabled={disabled || undefined}
        data-shape={shape}
        data-aspect={aspect.toFixed(4)}
        data-x={point.x}
        data-y={point.y}
        data-zoom={point.zoom}
        {...viewport.handlers}
        data-settling={viewport.settling || undefined}
        onKeyDown={keys}
        data-component="ProfileCropEditor"
      >
        <div ref={viewport.frame} className="pce-image-frame" style={{ left: f.left, top: f.top, width: f.width, height: f.height }}>
          <img src={src} alt={alt} draggable={false}
            style={layout ? { transform: cropImageTransform(viewport.visual) } : { visibility: "hidden" }}
            onLoad={(event) => setNatural({ width: event.currentTarget.naturalWidth, height: event.currentTarget.naturalHeight })}
            data-component="ProfileCropEditor" />
        </div>
        {annotation && layout && f.width > 0 && <div className="pce-drawing" data-active={drawingEnabled || undefined}
          style={{ left: f.left, top: f.top, width: f.width, height: f.height }}>
          {drawingEnabled ? <DrawingSurface strokes={projected} tools={tools} width={f.width} height={f.height} zoomable>
            <img src={src} alt="" draggable={false} style={{ width: layout.width, height: layout.height, left: layout.left, top: layout.top }} data-component="ProfileCropEditor" />
          </DrawingSurface> : <DrawingInk strokes={projected} width={f.width} height={f.height} />}
        </div>}
        {W > 0 ? (
          <svg className="pce-overlay" width={W} height={H} viewBox={`0 0 ${W} ${H}`} aria-hidden="true" data-component="ProfileCropEditor">
            <defs>
              <clipPath id={clip}><path d={rect(f.left, f.top, f.width, f.height)} /></clipPath>
            </defs>
            {/* Outside the crop: never uploaded, dimmed. */}
            <path className="pce-outside" data-overlay="outside" fillRule="evenodd" d={`${rect(0, 0, W, H)}${rect(f.left, f.top, f.width, f.height)}`} />
            {/* Inside the crop but outside the circle or under the curve: uploaded, not shown there. */}
            <path className="pce-corners" data-overlay={shape === "picture" ? "circle-corners" : "curve-corners"} fillRule="evenodd" clipPath={`url(#${clip})`}
              d={`${rect(f.left, f.top, f.width, f.height)}${ellipse(inner.cx, inner.cy, inner.rx, inner.ry)}`} />
            <path className="pce-inner" data-overlay={shape === "picture" ? "circle" : "curve"} clipPath={`url(#${clip})`} d={ellipse(inner.cx, inner.cy, inner.rx, inner.ry)} />
            {shape === "header" ? (
              // Where the profile picture sits over the header (a hint).
              <circle className="pce-portrait" cx={f.left + f.width / 2} cy={f.top + f.height * (0.656 + 0.218 * aspect)} r={f.width * 0.218} clipPath={`url(#${clip})`} />
            ) : null}
            <path className="pce-frame" data-overlay={shape === "picture" ? "square" : "frame"} d={rect(f.left, f.top, f.width, f.height)} />
          </svg>
        ) : null}
      </div>
      <span id={hintId} className="sr-only">{t("profile.cropHint")}</span>
      {annotation && <button type="button" className="button outline pce-draw-toggle" aria-pressed={drawingEnabled}
        disabled={disabled || !natural} onClick={() => { tools.reset(); setDrawing(!drawing); }}><EditorIconSvg name="draw" size={18} />{t("profile.draw")}</button>}
      {drawingEnabled && <DrawingTools tools={tools} />}
      {!drawingEnabled && <label className="pce-zoom" data-component="ProfileCropEditor">
        <span data-component="ProfileCropEditor">{t("profile.zoom")}</span>
        <input type="range" min={100} max={MAX_ZOOM * 100} step={1} value={percent(point.zoom)} disabled={disabled}
          aria-label={t("profile.a11yZoomOf", { label })} aria-valuetext={`${percent(point.zoom)} %`} // i18n-ignore: a number and the percent sign
          onChange={(event) => onChange({ ...point, zoom: event.currentTarget.valueAsNumber / 100 })} data-component="ProfileCropEditor" />
      </label>}
    </div>
  );
}
