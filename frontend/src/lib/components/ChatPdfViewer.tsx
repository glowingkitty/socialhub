import { useEffect, useState } from "react";
import type { PDFDocumentLoadingTask, PDFDocumentProxy } from "pdfjs-dist";
import "./ChatMediaViewer.css";

interface Props {
  url: string;
  name: string;
}

export default function ChatPdfViewer({ url, name }: Props) {
  const [pdf, setPdf] = useState<PDFDocumentProxy>();
  const [page, setPage] = useState(1);
  const [error, setError] = useState(false);
  const [image, setImage] = useState<HTMLCanvasElement>();
  const [host, setHost] = useState<HTMLDivElement | null>(null);

  useEffect(() => {
    let cancelled = false;
    let task: PDFDocumentLoadingTask | undefined;
    void (async () => {
      const [source, { loadPdf }] = await Promise.all([fetch(url).then((response) => response.arrayBuffer()), import("#lib/pdf-render")]);
      if (cancelled) return;
      task = loadPdf(source);
      const document = await task.promise;
      if (!cancelled) setPdf(document);
    })().catch(() => { if (!cancelled) setError(true); });
    return () => {
      cancelled = true;
      void task?.destroy().catch(() => {});
    };
  }, [url]);

  useEffect(() => {
    if (!pdf) return;
    let cancelled = false;
    const canvas = document.createElement("canvas");
    canvas.setAttribute("role", "img");
    canvas.setAttribute("aria-label", `${name}, page ${page}`);
    void import("#lib/pdf-render").then(({ renderPdfPage }) => renderPdfPage(pdf, page, canvas, 1800))
      .then(() => { if (!cancelled) setImage(canvas); })
      .catch(() => { if (!cancelled) setError(true); });
    return () => { cancelled = true; };
  }, [pdf, page, name]);

  useEffect(() => {
    if (image && host) host.replaceChildren(image);
  }, [image, host]);

  function turn(offset: number) {
    setImage(undefined);
    setError(false);
    setPage((number) => number + offset);
  }

  return (
    <section className="cmv-pdf" data-component="ChatPdfViewer" aria-label={name}>
      {image && !error ? <div className="cmv-pdf-page" ref={setHost} /> : (
        <p role="status">{error ? "This page couldn’t be displayed. Use Download to open the PDF." : "Opening PDF…"}</p>
      )}
      {pdf && pdf.numPages > 1 && (
        <div className="cmv-pdf-controls" role="group" aria-label="PDF pages">
          <button type="button" className="button" onClick={() => turn(-1)} disabled={page === 1}>Previous page</button>
          <span aria-live="polite">{page} / {pdf.numPages}</span>
          <button type="button" className="button" onClick={() => turn(1)} disabled={page === pdf.numPages}>Next page</button>
        </div>
      )}
    </section>
  );
}
