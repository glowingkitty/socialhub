import { useState } from "react";
import Modal from "#lib/Modal";
import { exportSketch, type InkStroke } from "#lib/drawing";
import DrawingSurface, { DrawingTools, useDrawing } from "./DrawingSurface";
import { EditorIconSvg } from "./PhotoEditorIcons";
import { t } from "#lib/i18n";
import "./PhotoEditor.css";

export default function SketchEditor({ onCancel, onDone }: { onCancel: () => void; onDone: (file: File) => void }) {
  const [strokes, setStrokes] = useState<InkStroke[]>([]);
  const tools = useDrawing(strokes, setStrokes, true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  return <Modal aria-label={t("drawing.sketch")} className="photo-editor sketch-editor" data-component="PhotoEditor" onClose={() => { if (!busy) onCancel(); }}>
    <header className="photo-editor-bar">
      <button type="button" className="photo-editor-icon" aria-label={t("common.cancel")} disabled={busy} onClick={onCancel}><EditorIconSvg name="cancel" /></button>
      <h2>{t("drawing.sketch")}</h2>
      <button type="button" className="photo-editor-icon photo-editor-done" aria-label={t("drawing.addSketch")} disabled={!strokes.length || busy}
        onClick={() => {
          setBusy(true);
          void exportSketch(strokes).then(onDone, (failure: Error) => { setError(failure.message); setBusy(false); });
        }}><EditorIconSvg name="done" /></button>
    </header>
    <div className="photo-editor-stage">
      <div className="photo-editor-area"><DrawingSurface strokes={strokes} tools={tools} width={1440} height={1080} zoomable /></div>
    </div>
    <div className="photo-editor-controls">
      <DrawingTools tools={tools} />
      {error && <p role="alert">{error}</p>}
    </div>
  </Modal>;
}
