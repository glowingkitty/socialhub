import { useEffect, useId, useMemo, useRef, useState, type CSSProperties, type KeyboardEvent, type PointerEvent } from "react";
import { AspectIcon, EditorIconSvg, type EditorIcon } from "./PhotoEditorIcons";
import Modal from "#lib/Modal";
import {
  ADJUSTMENTS, ASPECTS, FILTERS, FULL_CROP, ORIGINAL_EDIT, STRAIGHTEN_LIMIT, aspectRatio, frameSize, isOriginal,
  editGeometry, moveCrop, resizeCrop, turnClockwise, withAspect, type Corner, type CropRect, type FilterId, type PhotoEdit,
} from "#lib/photo-edit";
import { downscale, drawEdit, openPhoto, projectInk, type OpenPhoto } from "#lib/photo-edit-canvas";
import DrawingSurface, { DrawingTools, useDrawing } from "./DrawingSurface";
import type { InkStroke } from "#lib/drawing";
import "./PhotoEditor.css";
import { t } from "#lib/i18n";
import type { PlainKey } from "#lib/moderation-copy";

export interface PhotoEditorProps {
  /** The original photo (never the edited copy): every edit starts from it. */
  source: Blob;
  /** The settings saved with the attachment, if it was edited before. */
  initial?: PhotoEdit | null;
  /** Size to assume when the photo has no intrinsic size (SVG fixtures). */
  fallbackSize?: { width: number; height: number };
  initialTab?: "crop" | "draw";
  onCancel: () => void;
  /** `null`: back to the original photo. */
  onDone: (edit: PhotoEdit | null) => void;
}

type Tab = "crop" | "adjust" | "filters" | "draw";
const TABS: readonly [Tab, PlainKey, EditorIcon][] = [["crop", "composer.photoToolCrop", "crop"], ["adjust", "composer.photoToolAdjust", "adjust"], ["filters", "composer.photoToolFilters", "filters"], ["draw", "composer.photoToolDraw", "draw"]];
const ADJUST_ICON: Record<string, EditorIcon> = { brightness: "brightness", contrast: "contrast", saturation: "saturation", warmth: "warmth" };
/** Live previews are drawn from a copy at most this long (the result uses the original). */
const PREVIEW_EDGE = 1200;
const SWATCH_EDGE = 96;
const KEY_STEP = 0.02;

interface Drag { pointer: number; corner: Corner | null; x: number; y: number; crop: CropRect; width: number; height: number }

export default function PhotoEditor({ source, initial, fallbackSize, initialTab = "crop", onCancel, onDone }: PhotoEditorProps) {
  const id = useId();
  const [edit, setEdit] = useState<PhotoEdit>(initial ?? ORIGINAL_EDIT);
  const [tab, setTab] = useState<Tab>(initialTab);
  const [photo, setPhoto] = useState<OpenPhoto | null>(null);
  const [error, setError] = useState("");
  const canvas = useRef<HTMLCanvasElement>(null);
  const area = useRef<HTMLDivElement>(null);
  const drag = useRef<Drag | null>(null);
  const tabs = useRef<(HTMLButtonElement | null)[]>([]);

  useEffect(() => {
    let active = true;
    let opened: OpenPhoto | undefined;
    void openPhoto(source, fallbackSize).then((full) => {
      opened = full;
      if (!active) { full.dispose(); return; }
      setPhoto(downscale(full, PREVIEW_EDGE));
    }, (failure: Error) => { if (active) setError(failure.message); });
    return () => {
      active = false;
      opened?.dispose();
    };
  }, [source]);

  // Crop and rotate shows the whole turned frame under the crop; the other tabs show the result.
  const shown = tab === "crop" ? { ...edit, crop: FULL_CROP } : tab === "draw" ? { ...edit, strokes: undefined } : edit;
  const visibleStrokes = useMemo(() => photo && edit.strokes ? projectInk(edit.strokes, photo, edit, PREVIEW_EDGE) : [], [photo, edit]);
  const geometry = photo && editGeometry(edit, photo.width, photo.height, PREVIEW_EDGE);
  const drawing = useDrawing(visibleStrokes, (next) => {
    if (!photo) return;
    const sourceByProjected = new Map(visibleStrokes.map((stroke, i) => [stroke, edit.strokes![i]]));
    const strokes: InkStroke[] = next.map((stroke) => sourceByProjected.get(stroke) ?? projectInk([stroke], photo, edit, PREVIEW_EDGE, true)[0]);
    setEdit((current) => ({ ...current, strokes }));
  });
  useEffect(() => {
    if (!photo || !canvas.current) return;
    const frame = requestAnimationFrame(() => {
      if (canvas.current) drawEdit(canvas.current, photo, shown, PREVIEW_EDGE);
    });
    return () => cancelAnimationFrame(frame);
  }, [photo, tab, JSON.stringify(shown)]);

  const swatches = useMemo(() => {
    if (!photo) return {} as Partial<Record<FilterId | "none", string>>;
    const small = downscale(photo, SWATCH_EDGE);
    const entries = [null, ...FILTERS.map(({ id }) => id)].map((filter) => {
      const target = drawEdit(document.createElement("canvas"), small,
        { ...ORIGINAL_EDIT, filter, filterStrength: 1 }, SWATCH_EDGE);
      return [filter ?? "none", target.toDataURL("image/png")] as const;
    });
    return Object.fromEntries(entries) as Partial<Record<FilterId | "none", string>>;
  }, [photo]);

  const frame = photo ? frameSize(photo.width, photo.height, edit.turns) : { width: 4, height: 3 };
  const ratio = aspectRatio(edit.aspect);
  const shownRatio = tab === "crop" ? frame.width / frame.height
    : (edit.crop.width * frame.width) / (edit.crop.height * frame.height);
  const update = (change: Partial<PhotoEdit>) => setEdit((current) => ({ ...current, ...change }));

  function startDrag(event: PointerEvent<HTMLElement>, corner: Corner | null) {
    const box = area.current?.getBoundingClientRect();
    if (!box || event.button > 0) return;
    event.preventDefault();
    event.stopPropagation();
    event.currentTarget.setPointerCapture(event.pointerId);
    drag.current = { pointer: event.pointerId, corner, x: event.clientX, y: event.clientY, crop: edit.crop, width: box.width, height: box.height };
  }
  function moveDrag(event: PointerEvent<HTMLElement>) {
    const current = drag.current;
    if (!current || current.pointer !== event.pointerId) return;
    const dx = (event.clientX - current.x) / current.width;
    const dy = (event.clientY - current.y) / current.height;
    const crop = current.corner
      ? resizeCrop(current.crop, current.corner, dx, dy, frame, ratio)
      : moveCrop(current.crop, dx, dy);
    update({ crop });
  }
  function endDrag(event: PointerEvent<HTMLElement>) {
    if (drag.current?.pointer === event.pointerId) drag.current = null;
  }

  function cropKeys(event: KeyboardEvent<HTMLDivElement>) {
    const offsets: Record<string, [number, number]> = {
      ArrowLeft: [-KEY_STEP, 0], ArrowRight: [KEY_STEP, 0], ArrowUp: [0, -KEY_STEP], ArrowDown: [0, KEY_STEP],
    };
    const offset = offsets[event.key];
    if (!offset) return;
    event.preventDefault();
    const [dx, dy] = offset;
    update({ crop: event.shiftKey ? resizeCrop(edit.crop, "se", dx, dy, frame, ratio) : moveCrop(edit.crop, dx, dy) });
  }

  function tabKeys(event: KeyboardEvent<HTMLDivElement>) {
    if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
    event.preventDefault();
    const index = TABS.findIndex(([value]) => value === tab);
    const next = (index + (event.key === "ArrowRight" ? 1 : TABS.length - 1)) % TABS.length;
    if (TABS[next][0] === "draw") drawing.reset();
    setTab(TABS[next][0]);
    tabs.current[next]?.focus();
  }

  const crop = edit.crop;
  return (
    <Modal aria-label={t("composer.photoEditTitle")} className="photo-editor" data-component="PhotoEditor" onClose={onCancel}>
      <header className="photo-editor-bar">
        <button type="button" className="photo-editor-icon" aria-label={t("common.cancel")} title={t("common.cancel")} onClick={onCancel}><EditorIconSvg name="cancel" /></button>
        <h2 className="sr-only">{t("composer.photoEditTitle")}</h2>
        <span className="photo-editor-spacer" />
        <button type="button" className="photo-editor-icon" aria-label={t("composer.photoReset")} title={t("composer.photoResetHint")} disabled={isOriginal(edit)}
          onClick={() => { setEdit(ORIGINAL_EDIT); drawing.reset(); }}><EditorIconSvg name="reset" /></button>
        <button type="button" className="photo-editor-icon photo-editor-done" aria-label={t("common.done")} title={t("common.done")} disabled={!photo}
          onClick={() => onDone(isOriginal(edit) ? null : edit)}><EditorIconSvg name="done" /></button>
      </header>
      <div className="photo-editor-stage">
        {error ? <p role="alert">{error}</p> : (
          <div ref={area} className="photo-editor-area" style={{ "--photo-ratio": shownRatio } as CSSProperties} data-ready={!!photo || undefined}>
            {tab === "draw" && geometry ? (
              <DrawingSurface strokes={visibleStrokes} tools={drawing} width={geometry.width} height={geometry.height} zoomable>
                <canvas ref={canvas} role="img" aria-label={t("composer.photoPreview")} />
              </DrawingSurface>
            ) : <canvas ref={canvas} role="img" aria-label={t("composer.photoPreview")} />}
            {tab === "crop" && photo && <div className="photo-editor-crop" role="group" tabIndex={0}
              aria-label={t("composer.photoCropAreaKeys")}
              aria-describedby={`${id}-crop-size`}
              style={{ left: `${crop.x * 100}%`, top: `${crop.y * 100}%`, width: `${crop.width * 100}%`, height: `${crop.height * 100}%` }}
              onKeyDown={cropKeys} onPointerDown={(event) => startDrag(event, null)}
              onPointerMove={moveDrag} onPointerUp={endDrag} onPointerCancel={endDrag}>
              {(["nw", "ne", "sw", "se"] as const).map((corner) => <span key={corner} className="photo-editor-handle" data-corner={corner}
                aria-hidden="true" onPointerDown={(event) => startDrag(event, corner)}
                onPointerMove={moveDrag} onPointerUp={endDrag} onPointerCancel={endDrag} />)}
              <span id={`${id}-crop-size`} className="sr-only">
                {t("composer.photoPixels", { width: Math.round(crop.width * frame.width), height: Math.round(crop.height * frame.height) })}
              </span>
            </div>}
          </div>
        )}
      </div>
      <div className="photo-editor-controls">
        <div role="tablist" aria-label={t("composer.photoTools")} className="photo-editor-tabs" onKeyDown={tabKeys}>
          {TABS.map(([value, label, icon], index) => <button key={value} ref={(node) => { tabs.current[index] = node; }}
            type="button" role="tab" id={`${id}-tab-${value}`} aria-controls={`${id}-panel`} aria-selected={tab === value}
            aria-label={t(label)} title={t(label)}
            tabIndex={tab === value ? 0 : -1} onClick={() => { if (tab !== "draw" && value === "draw") drawing.reset(); setTab(value); }}><EditorIconSvg name={icon} /></button>)}
        </div>
        <div id={`${id}-panel`} role="tabpanel" aria-labelledby={`${id}-tab-${tab}`} className="photo-editor-panel">
          {tab === "crop" && <>
            <div className="photo-editor-chips" role="group" aria-label={t("composer.photoCropShape")}>
              {ASPECTS.map(({ id: aspect, label }) => <button key={aspect} type="button" aria-pressed={edit.aspect === aspect}
                aria-label={t(label)} title={aspect === "free" ? t("composer.photoFreeCrop") : t("composer.photoCropTo", { shape: t(label) })}
                disabled={!photo} onClick={() => photo && setEdit(withAspect(edit, aspect, photo.width, photo.height))}><AspectIcon aspect={aspect} /></button>)}
              <button type="button" aria-label={t("composer.photoRotate")} title={t("composer.photoRotate")} disabled={!photo}
                onClick={() => photo && setEdit(turnClockwise(edit, photo.width, photo.height))}><EditorIconSvg name="rotate" /></button>
            </div>
            <Slider label={t("composer.photoStraighten")} icon="straighten" min={-STRAIGHTEN_LIMIT} max={STRAIGHTEN_LIMIT} step={0.5} value={edit.straighten}
              text={`${edit.straighten}°`} onChange={(straighten) => update({ straighten })} />
          </>}
          {tab === "draw" && <DrawingTools tools={drawing} />}
          {tab === "adjust" && ADJUSTMENTS.map(({ id: key, label }) => <Slider key={key} label={t(label)} icon={ADJUST_ICON[key]} min={-100} max={100} step={1}
            value={Math.round(edit[key] * 100)} text={String(Math.round(edit[key] * 100))}
            onChange={(value) => update({ [key]: value / 100 })} />)}
          {tab === "filters" && <>
            <div className="photo-editor-filters" role="group" aria-label={t("composer.photoToolFilters")}>
              {[{ id: null, label: "composer.photoFilterNone" as PlainKey }, ...FILTERS].map(({ id: filter, label }) => <button key={filter ?? "none"} type="button"
                aria-pressed={edit.filter === filter} onClick={() => update({ filter, filterStrength: filter === edit.filter ? edit.filterStrength : 1 })}>
                {swatches[filter ?? "none"] ? <img src={swatches[filter ?? "none"]} alt="" /> : <span className="photo-editor-swatch" />}
                <span>{t(label)}</span>
              </button>)}
            </div>
            {edit.filter && <Slider label={t("composer.photoFilterStrength", { filter: t(FILTERS.find(({ id: filter }) => filter === edit.filter)?.label ?? "composer.photoFilterNone") })} min={0} max={100} step={1}
              value={Math.round(edit.filterStrength * 100)} text={`${Math.round(edit.filterStrength * 100)}%`}
              onChange={(value) => update({ filterStrength: value / 100 })} />}
          </>}
        </div>
      </div>
    </Modal>
  );
}

function Slider({ label, icon, min, max, step, value, text, onChange }: {
  label: string; icon?: EditorIcon; min: number; max: number; step: number; value: number; text: string; onChange: (value: number) => void;
}) {
  const id = useId();
  return <div className="photo-editor-slider" data-icon={icon ? "" : undefined} title={label}>
    {icon ? <label htmlFor={id} className="photo-editor-slider-icon"><EditorIconSvg name={icon} size={20} /><span className="sr-only">{label}</span></label>
      : <label htmlFor={id}>{label}</label>}
    <output htmlFor={id} aria-hidden="true">{text}</output>
    <input id={id} type="range" min={min} max={max} step={step} value={value} aria-valuetext={text}
      onChange={(event) => onChange(event.currentTarget.valueAsNumber)}
      onDoubleClick={() => onChange(min < 0 ? 0 : max)} />
  </div>;
}
