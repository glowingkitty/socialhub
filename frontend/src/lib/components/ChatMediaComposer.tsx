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
import { t, useLanguage } from "#lib/i18n";
import type { PlainKey } from "#lib/chat-actions";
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
const choices: readonly (readonly [number, PlainKey])[] = [[10, "chats.keepFor10s"], [60, "chats.keepFor1m"], [3600, "chats.keepFor1h"], [86400, "chats.keepFor1d"]];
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
    ? <video src={url} aria-label={thumbnail ? undefined : t("chats.a11yVideoPreview")} aria-hidden={thumbnail || undefined} controls={!thumbnail} preload="metadata" playsInline muted={thumbnail} />
    : <img src={url} draggable={false} alt={thumbnail ? "" : t("chats.photoPreview")} />;
}

export default function ChatMediaComposer({ chatName, initialFiles, initialCaption, limit, canExpire, onClose, onSend }: Props) {
  useLanguage();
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
      setError(failure instanceof Error ? failure.message : t("chats.photoEditorError"));
    } finally { setBusy(false); }
  }
  async function send() {
    setBusy(true);
    setError("");
    try {
      const files = await Promise.all(items.map(({ file }) => rasterAttachment(file)));
      await onSend(caption.trim(), files, canExpire ? policy : undefined);
    } catch (error) {
      setError(error instanceof Error ? error.message : t("chats.mediaSendError"));
    } finally { setBusy(false); }
  }
  if (!item) return null;
  const timed = policy?.kind === "timed" ? choices.find(([seconds]) => seconds === policy.seconds)?.[1] : undefined;
  const label = policy?.kind === "once" ? t("chats.viewOnce") : timed ? t(timed) : t("chats.keptInChat");
  return <>
    <Modal aria-label={t("chats.sendTo", { name: chatName })} className="chat-media-composer" onClose={() => { if (!busy) onClose(); }}>
      <header><button type="button" aria-label={t("chats.a11yCloseMediaComposer")} disabled={busy} onClick={onClose}>×</button><h2>{t("chats.sendTo", { name: chatName })}</h2></header>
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
          <button type="button" aria-label={t("chats.a11yCropRotate")} disabled={busy} onClick={() => void openEditor(item, "crop")}><EditorIconSvg name="crop" /></button>
          <button type="button" aria-label={t("chats.a11yDraw")} disabled={busy} onClick={() => void openEditor(item, "draw")}><EditorIconSvg name="draw" /></button>
        </>}
        {items.length < limit && <button type="button" aria-label={t("chats.a11yAddSketch")} disabled={busy} onClick={() => setSketch(true)}><EditorIconSvg name="draw" /></button>}
        {canExpire && <button type="button" aria-label={t("chats.a11yMediaTimer")} aria-expanded={timer} disabled={busy} onClick={() => setTimer(!timer)}><span aria-hidden="true">◷</span></button>}
        <span>{label}</span>
      </div>
      {timer && <div className="chat-media-options" aria-label={t("chats.a11yMediaRetention")}>
        <button type="button" onClick={() => { setPolicy(undefined); setTimer(false); }}>{t("chats.keptInChat")}</button>
        <button type="button" onClick={() => { setPolicy({ kind: "once" }); setTimer(false); }}>{t("chats.viewOnce")}</button>
        {choices.map(([seconds, key]) => <button key={seconds} type="button" onClick={() => { setPolicy({ kind: "timed", seconds }); setTimer(false); }}>{t(key)}</button>)}
      </div>}
      {policy?.kind === "once" && <p className="chat-media-warning">{t("chats.screenshotWarning")}</p>}
      <div className="chat-media-strip" aria-label={t("chats.a11yAttachments")}>
        {items.map((entry, i) => <div key={entry.id}>
          <button type="button" aria-pressed={i === index} aria-label={t("chats.a11yPreviewAttachment", { number: i + 1 })} onClick={() => move(i)}><Asset file={entry.file} thumbnail /></button>
          <button type="button" className="chat-media-remove" aria-label={t("chats.a11yRemoveAttachmentNumber", { number: i + 1 })} disabled={busy} onClick={() => {
            if (items.length === 1) { onClose(); return; }
            setItems(items.filter(({ id }) => id !== entry.id));
            move(Math.min(i < index ? index - 1 : index, items.length - 2));
          }}>×</button>
        </div>)}
        <button type="button" disabled={busy || items.length >= limit} aria-label={t("chats.a11yAddMoreMedia")} onClick={() => adding.current?.click()}>+</button>
        <input ref={adding} type="file" accept="image/*,video/*" multiple hidden onChange={(event) => {
          const files = [...event.currentTarget.files ?? []].filter(isChatMediaFile).slice(0, limit - items.length);
          event.currentTarget.value = "";
          if (files.length) { setIndex(items.length); setItems([...items, ...files.map(draft)]); setTimer(false); }
        }} />
      </div>
      <footer>
        <textarea aria-label={t("chats.a11yCaption")} value={caption} onChange={(event) => setCaption(event.target.value)} rows={1} placeholder={t("chats.captionPlaceholder")} disabled={busy} />
        <button type="button" disabled={busy} onClick={() => void send()}>{busy ? t("chats.preparing") : t("common.send")}</button>
      </footer>
      {error && <p role="alert">{error}</p>}
    </Modal>
    {editing && <PhotoEditor source={editing.source} initial={editing.item.edit} initialTab={editing.tab} onCancel={() => setEditing(undefined)} onDone={(result) => {
      setEditing(undefined);
      setBusy(true);
      const exported = result ? exportEdit(editing.source, result) : Promise.resolve(editing.source);
      void exported.then(
        (file) => patch(editing.item.id, (value) => ({ ...value, file, edit: result })),
        () => setError(t("chats.photoEditsError")),
      ).finally(() => setBusy(false));
    }} />}
    {sketch && <SketchEditor onCancel={() => setSketch(false)} onDone={(file) => {
      setSketch(false);
      setIndex(items.length);
      setItems([...items, draft(file)]);
    }} />}
  </>;
}
