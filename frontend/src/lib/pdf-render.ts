import { AnnotationMode, getDocument, GlobalWorkerOptions, type PDFDocumentProxy } from "pdfjs-dist/legacy/build/pdf.mjs";
import worker from "pdfjs-dist/legacy/build/pdf.worker.min.mjs?url";

GlobalWorkerOptions.workerSrc = worker;

const assets = import.meta.glob<string>(
  "/node_modules/pdfjs-dist/{cmaps/*.bcmap,standard_fonts/*.{pfb,ttf},wasm/*.wasm}",
  { eager: true, import: "default", query: "?url" },
);
const folders: Record<string, string> = { cMapUrl: "cmaps", standardFontDataUrl: "standard_fonts", wasmUrl: "wasm" };

class LocalPdfAssets {
  async fetch({ kind, filename }: { kind: string; filename: string }) {
    const url = assets[`/node_modules/pdfjs-dist/${folders[kind]}/${filename}`];
    if (!url) throw new Error("Missing PDF rendering resource");
    const result = await fetch(url);
    if (!result.ok) throw new Error("Could not read PDF rendering resource");
    return new Uint8Array(await result.arrayBuffer());
  }
}

export function loadPdf(data: ArrayBuffer) {
  return getDocument({
    data, useWorkerFetch: false, BinaryDataFactory: LocalPdfAssets,
    enableXfa: false, maxImageSize: 24_000_000,
  });
}

/** Limit the canvas even if the source declares an unusually large page. */
export async function renderPdfPage(pdf: PDFDocumentProxy, pageNumber: number, canvas: HTMLCanvasElement, pixels: number, signal?: AbortSignal) {
  signal?.throwIfAborted();
  const page = await pdf.getPage(pageNumber);
  signal?.throwIfAborted();
  const { width, height } = page.getViewport({ scale: 1 });
  if (!(width > 0 && height > 0 && Number.isFinite(width + height))) throw new Error("Invalid PDF page size");
  const viewport = page.getViewport({ scale: pixels / Math.max(width, height) });
  canvas.width = Math.max(1, Math.ceil(viewport.width));
  canvas.height = Math.max(1, Math.ceil(viewport.height));
  const render = page.render({ canvas, viewport, annotationMode: AnnotationMode.DISABLE });
  const cancel = () => render.cancel();
  signal?.addEventListener("abort", cancel, { once: true });
  try {
    await render.promise;
  } finally {
    signal?.removeEventListener("abort", cancel);
  }
}
