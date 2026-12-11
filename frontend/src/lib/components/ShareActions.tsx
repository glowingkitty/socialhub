import { createPortal } from "react-dom";
import { useState } from "react";
import Modal from "#lib/Modal";
import PostComposer, { focusPostComposer } from "./PostComposer";

/** Reposting publishes a reference to the original. Quoting adds editable commentary. */
export default function ShareActions({ link }: { link: string }) {
  const [mode, setMode] = useState<"Repost" | "Quote" | null>(null);
  return <>
    <div className="post-share-publish">
      <button className="button outline" type="button" onClick={() => setMode("Repost")}>Repost</button>
      <button className="button outline" type="button" onClick={() => setMode("Quote")}>Quote</button>
    </div>
    {mode && createPortal(<Modal aria-label={mode} className="modal share-compose" onClose={() => setMode(null)}>
      <button className="button" type="button" onClick={() => setMode(null)}>Close {mode.toLowerCase()}</button>
      <div ref={(node) => { if (node && mode === "Quote") requestAnimationFrame(() => focusPostComposer(node)); }}>
        <PostComposer shareReference={mode === "Quote" ? `\n\n${link}` : link} onPublished={() => setMode(null)} />
      </div>
    </Modal>, document.body)}
  </>;
}
