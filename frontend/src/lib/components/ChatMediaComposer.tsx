import { useEffect, useRef, useState, type PointerEvent } from "react";
import Modal from "#lib/Modal";
import { isChatMediaFile } from "#lib/chat-media";
import { rasterAttachment } from "#lib/svg-attachments";
import type { ChatMediaPolicy } from "#lib/types";
import { exportEdit, openPhoto } from "#lib/photo-edit-canvas";
import { ORIGINAL_EDIT } from "#lib/photo-edit";
import { EditorIconSvg } from "./PhotoEditorIcons";
import PhotoEditor from "./PhotoEditor";
import "./ChatMediaComposer.css";

interface Props {
  chatName: string;
  initialFiles: File[];
  initialCaption: string;
  limit: number;
  canExpire: boolean;
  onClose: () => void;
  onSend: (caption: string, files: File[], expiry?: ChatMediaPolicy) => Promise<void>;
}

type Point = { x: number; y: number };
type Stroke = { color: string; width: number; points: Point[] };
type Draft = { id: string; file: File; strokes: Stroke[]; redo: Stroke[] };
const colors = ["#ffffff", "#151515", "#fa3e57", "#ffcd48", "#43d990", "#53a0ff"];
const pens = [0.006, 0.015, 0.035];
const choices = [[10, "10 seconds"], [60, "1 minute"], [3600, "1 hour"], [86400, "1 day"]] as const;
const video = (file: File) => /^video\//.test(file.type) || /\.(mp4|webm|mov|m4v)$/i.test(file.name);
const draft = (file: File): Draft => ({ id: crypto.randomUUID(), file, strokes: [], redo: [] });

function paint(canvas: HTMLCanvasElement, strokes: Stroke[]) {
  const ctx = canvas.getContext("2d");
  if (!ctx) return;
  const { width, height } = canvas;
  for (const stroke of strokes) {
    const [start, ...points] = stroke.points;
    ctx.beginPath();
    ctx.strokeStyle = stroke.color;
    ctx.lineWidth = Math.min(width, height) * stroke.width;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.moveTo(start.x * width, start.y * height);
    if (!points.length) ctx.lineTo(start.x * width + 0.1, start.y * height);
    for (const point of points) ctx.lineTo(point.x * width, point.y * height);
    ctx.stroke();
  }
}

async function render(item: Draft) {
  const file = await rasterAttachment(item.file);
  if (!item.strokes.length) return file;
  const photo = await openPhoto(file);
  try {
    const scale = Math.min(1, 2560 / Math.max(photo.width, photo.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(photo.width * scale));
    canvas.height = Math.max(1, Math.round(photo.height * scale));
    const context = canvas.getContext("2d");
    if (!context) throw new Error("Couldn’t render the drawing.");
    context.drawImage(photo.source, 0, 0, canvas.width, canvas.height);
    paint(canvas, item.strokes);
    const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/png"));
    if (!blob) throw new Error("Couldn’t save the drawing.");
    return new File([blob], item.file.name.replace(/\.[^.]+$/, "") + ".png", { type: blob.type });
  } finally { photo.dispose(); }
}

function Asset({ file, thumbnail = false }: { file: File; thumbnail?: boolean }) {
  const [url, setUrl] = useState("");
  useEffect(() => {
    let disposed = false;
    let url = "";
    setUrl("");
    void rasterAttachment(file).then((source) => {
      if (disposed) return;
      url = URL.createObjectURL(source);
      setUrl(url);
    }).catch(() => {});
    return () => { disposed = true; if (url) URL.revokeObjectURL(url); };
  }, [file]);
  if (!url) return null;
  return video(file)
    ? <video src={url} aria-label={thumbnail ? undefined : "Video preview"} aria-hidden={thumbnail || undefined} controls={!thumbnail} preload="metadata" playsInline muted={thumbnail} />
    : <img src={url} draggable={false} alt={thumbnail ? "" : "Photo preview"} />;
}

export default function ChatMediaComposer({ chatName, initialFiles, initialCaption, limit, canExpire, onClose, onSend }: Props) {
  const [items, setItems] = useState(() => initialFiles.map(draft));
  const [index, setIndex] = useState(0);
  const [caption, setCaption] = useState(initialCaption);
  const [policy, setPolicy] = useState<ChatMediaPolicy>();
  const [tool, setTool] = useState<"draw" | "timer">();
  const [edit, setEdit] = useState<File>();
  const [color, setColor] = useState(colors[2]);
  const [pen, setPen] = useState(pens[1]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const adding = useRef<HTMLInputElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const swipe = useRef<number | null>(null);
  const drawing = useRef<number | null>(null);
  const item = items[index];

  function patch(id: string, change: (item: Draft) => Draft) {
    setItems((items) => items.map((item) => item.id === id ? change(item) : item));
  }
  function move(next: number) {
    setIndex(Math.max(0, Math.min(next, items.length - 1)));
    setTool(undefined);
  }
  useEffect(() => {
    const overlay = canvas.current;
    if (!overlay || !item) return;
    const redraw = () => {
      overlay.width = overlay.clientWidth;
      overlay.height = overlay.clientHeight;
      paint(overlay, item.strokes);
    };
    redraw();
    const observer = new ResizeObserver(redraw);
    observer.observe(overlay);
    return () => observer.disconnect();
  }, [item]);

  function point(event: PointerEvent<HTMLCanvasElement>) {
    const box = event.currentTarget.getBoundingClientRect();
    return { x: (event.clientX - box.left) / box.width, y: (event.clientY - box.top) / box.height };
  }
  async function send() {
    setBusy(true);
    setError("");
    try {
      const files = [];
      for (const item of items) files.push(await render(item));
      await onSend(caption.trim(), files, canExpire ? policy : undefined);
    } catch (error) {
      setError(error instanceof Error ? error.message : "Couldn’t send the media.");
    } finally { setBusy(false); }
  }
  if (!item) return null;
  const label = policy?.kind === "once" ? "View once" : policy?.kind === "timed"
    ? `Keep for ${choices.find(([seconds]) => seconds === policy.seconds)?.[1]} after opening` : "Kept in the chat";
  return <>
    <Modal aria-label={`Send to ${chatName}`} className="chat-media-composer" onClose={() => { if (!busy) onClose(); }}>
      <header><button type="button" aria-label="Close media composer" disabled={busy} onClick={onClose}>×</button><h2>Send to {chatName}</h2></header>
      <div className="chat-media-stage" onPointerDown={(event) => {
        if (tool !== "draw" && event.pointerType !== "mouse" && !(event.target instanceof HTMLVideoElement)) swipe.current = event.clientX;
      }} onPointerCancel={() => { swipe.current = null; }} onPointerUp={(event) => {
        if (swipe.current === null) return;
        const distance = event.clientX - swipe.current;
        swipe.current = null;
        if (Math.abs(distance) > 40) move(index + (distance < 0 ? 1 : -1));
      }}>
        <div className="chat-media-art" key={item.id}>
          <Asset file={item.file} />
          {!video(item.file) && <canvas ref={canvas} aria-label="Drawing overlay" data-drawing={tool === "draw" || undefined}
            onPointerDown={(event) => {
              if (tool !== "draw" || event.button !== 0 || drawing.current !== null) return;
              drawing.current = event.pointerId;
              event.currentTarget.setPointerCapture(event.pointerId);
              const start = point(event);
              patch(item.id, (value) => ({ ...value, strokes: [...value.strokes, { color, width: pen, points: [start] }], redo: [] }));
            }}
            onPointerMove={(event) => {
              if (drawing.current !== event.pointerId) return;
              const next = point(event);
              patch(item.id, (value) => {
                const last = value.strokes.at(-1);
                return last ? { ...value, strokes: [...value.strokes.slice(0, -1), { ...last, points: [...last.points, next] }] } : value;
              });
            }}
            onLostPointerCapture={() => { drawing.current = null; }} />}
        </div>
      </div>
      <div className="chat-media-tools">
        {!video(item.file) && <>
          <button type="button" aria-label="Crop and rotate" disabled={busy} onClick={() => {
            setTool(undefined);
            void render(item).then(setEdit, () => setError("Couldn’t open the photo editor."));
          }}><EditorIconSvg name="crop" /></button>
          <button type="button" aria-label="Draw" aria-pressed={tool === "draw"} disabled={busy} onClick={() => setTool(tool === "draw" ? undefined : "draw")}><span aria-hidden="true">✎</span></button>
        </>}
        {canExpire && <button type="button" aria-label="Media timer" aria-expanded={tool === "timer"} disabled={busy} onClick={() => setTool(tool === "timer" ? undefined : "timer")}><span aria-hidden="true">◷</span></button>}
        <span>{label}</span>
      </div>
      {tool === "timer" && <div className="chat-media-options" aria-label="Media retention">
        <button type="button" onClick={() => { setPolicy(undefined); setTool(undefined); }}>Kept in the chat</button>
        <button type="button" onClick={() => { setPolicy({ kind: "once" }); setTool(undefined); }}>View once</button>
        {choices.map(([seconds, duration]) => <button key={seconds} type="button" onClick={() => { setPolicy({ kind: "timed", seconds }); setTool(undefined); }}>Keep for {duration} after opening</button>)}
      </div>}
      {policy?.kind === "once" && <p className="chat-media-warning">People can still take screenshots or screen recordings in a browser.</p>}
      {tool === "draw" && <div className="chat-pen-options" aria-label="Drawing tools">
        {colors.map((value, i) => <button key={value} type="button" aria-label={["White", "Black", "Red", "Yellow", "Green", "Blue"][i]} aria-pressed={color === value} onClick={() => setColor(value)} style={{ backgroundColor: value }} />)}
        {pens.map((value, i) => <button key={value} type="button" aria-label={["Thin pen", "Medium pen", "Thick pen"][i]} aria-pressed={pen === value} onClick={() => setPen(value)}><span aria-hidden="true" style={{ fontSize: `${0.7 + i * 0.3}rem` }}>●</span></button>)}
        <button type="button" aria-label="Undo drawing" disabled={!item.strokes.length} onClick={() => patch(item.id, (value) => ({ ...value, redo: [...value.redo, ...value.strokes.slice(-1)], strokes: value.strokes.slice(0, -1) }))}>↶</button>
        <button type="button" aria-label="Redo drawing" disabled={!item.redo.length} onClick={() => patch(item.id, (value) => ({ ...value, strokes: [...value.strokes, ...value.redo.slice(-1)], redo: value.redo.slice(0, -1) }))}>↷</button>
        <button type="button" disabled={!item.strokes.length} onClick={() => patch(item.id, (value) => ({ ...value, strokes: [], redo: [] }))}>Clear drawing</button>
      </div>}
      <div className="chat-media-strip" aria-label="Attachments">
        {items.map((entry, i) => <div key={entry.id}>
          <button type="button" aria-pressed={i === index} aria-label={`Preview attachment ${i + 1}`} onClick={() => move(i)}><Asset file={entry.file} thumbnail /></button>
          <button type="button" className="chat-media-remove" aria-label={`Remove attachment ${i + 1}`} disabled={busy} onClick={() => {
            if (items.length === 1) { onClose(); return; }
            setItems(items.filter(({ id }) => id !== entry.id));
            move(Math.min(i < index ? index - 1 : index, items.length - 2));
          }}>×</button>
        </div>)}
        <button type="button" disabled={busy || items.length >= limit} aria-label="Add more media" onClick={() => adding.current?.click()}>+</button>
        <input ref={adding} type="file" accept="image/*,video/*" multiple hidden onChange={(event) => {
          const files = [...event.currentTarget.files ?? []].filter(isChatMediaFile).slice(0, limit - items.length);
          event.currentTarget.value = "";
          if (files.length) { setIndex(items.length); setItems([...items, ...files.map(draft)]); setTool(undefined); }
        }} />
      </div>
      <footer>
        <textarea aria-label="Caption" value={caption} onChange={(event) => setCaption(event.target.value)} rows={1} placeholder="Add a caption" disabled={busy} />
        <button type="button" disabled={busy} onClick={() => void send()}>{busy ? "Preparing…" : "Send"}</button>
      </footer>
      {error && <p role="alert">{error}</p>}
    </Modal>
    {edit && <PhotoEditor source={edit} initial={ORIGINAL_EDIT} onCancel={() => setEdit(undefined)} onDone={(result) => {
      setEdit(undefined);
      if (result) void exportEdit(edit, result).then(
        (file) => patch(item.id, (value) => ({ ...value, file, strokes: [], redo: [] })),
        () => setError("Couldn’t apply the crop."),
      );
    }} />}
  </>;
}
