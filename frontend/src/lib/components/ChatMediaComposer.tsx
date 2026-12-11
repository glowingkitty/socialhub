import { useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { isChatMediaFile } from "#lib/chat-media";
import { rasterAttachment } from "#lib/svg-attachments";
import type { ChatMediaPolicy } from "#lib/types";
import { exportEdit } from "#lib/photo-edit-canvas";
import type { PhotoEdit } from "#lib/photo-edit";
import { EditorIconSvg } from "./PhotoEditorIcons";
import PhotoEditor from "./PhotoEditor";
import SketchEditor from "./SketchEditor";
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

type Draft = { id: string; source: File; file: File; edit?: PhotoEdit | null };
const choices = [[10, "10 seconds"], [60, "1 minute"], [3600, "1 hour"], [86400, "1 day"]] as const;
const video = (file: File) => /^video\//.test(file.type) || /\.(mp4|webm|mov|m4v)$/i.test(file.name);
const draft = (file: File): Draft => ({ id: crypto.randomUUID(), source: file, file });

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
  const [timer, setTimer] = useState(false);
  const [editing, setEditing] = useState<{ item: Draft; source: File; tab: "crop" | "draw" }>();
  const [sketch, setSketch] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const adding = useRef<HTMLInputElement>(null);
  const swipe = useRef<number | null>(null);
  const item = items[index];

  function patch(id: string, change: (item: Draft) => Draft) {
    setItems((items) => items.map((item) => item.id === id ? change(item) : item));
  }
  function move(next: number) {
    setIndex(Math.max(0, Math.min(next, items.length - 1)));
    setTimer(false);
  }
  async function openEditor(item: Draft, tab: "crop" | "draw") {
    setBusy(true);
    setError("");
    try {
      setEditing({ item, tab, source: await rasterAttachment(item.source) });
    } catch (failure) {
      setError(failure instanceof Error ? failure.message : "Couldn’t open the photo editor.");
    } finally { setBusy(false); }
  }
  async function send() {
    setBusy(true);
    setError("");
    try {
      const files = await Promise.all(items.map(({ file }) => rasterAttachment(file)));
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
        if (event.pointerType !== "mouse" && !(event.target instanceof HTMLVideoElement)) swipe.current = event.clientX;
      }} onPointerCancel={() => { swipe.current = null; }} onPointerUp={(event) => {
        if (swipe.current === null) return;
        const distance = event.clientX - swipe.current;
        swipe.current = null;
        if (Math.abs(distance) > 40) move(index + (distance < 0 ? 1 : -1));
      }}>
        <div className="chat-media-art" key={item.id}>
          <Asset file={item.file} />
        </div>
      </div>
      <div className="chat-media-tools">
        {!video(item.file) && <>
          <button type="button" aria-label="Crop and rotate" disabled={busy} onClick={() => void openEditor(item, "crop")}><EditorIconSvg name="crop" /></button>
          <button type="button" aria-label="Draw" disabled={busy} onClick={() => void openEditor(item, "draw")}><EditorIconSvg name="draw" /></button>
        </>}
        {items.length < limit && <button type="button" aria-label="Add a sketch" disabled={busy} onClick={() => setSketch(true)}><EditorIconSvg name="draw" /></button>}
        {canExpire && <button type="button" aria-label="Media timer" aria-expanded={timer} disabled={busy} onClick={() => setTimer(!timer)}><span aria-hidden="true">◷</span></button>}
        <span>{label}</span>
      </div>
      {timer && <div className="chat-media-options" aria-label="Media retention">
        <button type="button" onClick={() => { setPolicy(undefined); setTimer(false); }}>Kept in the chat</button>
        <button type="button" onClick={() => { setPolicy({ kind: "once" }); setTimer(false); }}>View once</button>
        {choices.map(([seconds, duration]) => <button key={seconds} type="button" onClick={() => { setPolicy({ kind: "timed", seconds }); setTimer(false); }}>Keep for {duration} after opening</button>)}
      </div>}
      {policy?.kind === "once" && <p className="chat-media-warning">People can still take screenshots or screen recordings in a browser.</p>}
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
          if (files.length) { setIndex(items.length); setItems([...items, ...files.map(draft)]); setTimer(false); }
        }} />
      </div>
      <footer>
        <textarea aria-label="Caption" value={caption} onChange={(event) => setCaption(event.target.value)} rows={1} placeholder="Add a caption" disabled={busy} />
        <button type="button" disabled={busy} onClick={() => void send()}>{busy ? "Preparing…" : "Send"}</button>
      </footer>
      {error && <p role="alert">{error}</p>}
    </Modal>
    {editing && <PhotoEditor source={editing.source} initial={editing.item.edit} initialTab={editing.tab} onCancel={() => setEditing(undefined)} onDone={(result) => {
      setEditing(undefined);
      setBusy(true);
      const exported = result ? exportEdit(editing.source, result) : Promise.resolve(editing.source);
      void exported.then(
        (file) => patch(editing.item.id, (value) => ({ ...value, file, edit: result })),
        () => setError("Couldn’t apply the photo edits."),
      ).finally(() => setBusy(false));
    }} />}
    {sketch && <SketchEditor onCancel={() => setSketch(false)} onDone={(file) => {
      setSketch(false);
      setIndex(items.length);
      setItems([...items, draft(file)]);
    }} />}
  </>;
}
