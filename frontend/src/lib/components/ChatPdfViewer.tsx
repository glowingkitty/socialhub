import { useEffect, useEffectEvent, useLayoutEffect, useRef, useState, type PointerEvent } from "react";
import type { PDFDocumentLoadingTask, PDFDocumentProxy } from "pdfjs-dist";
import { t } from "#lib/i18n";
import "./ChatMediaViewer.css";

interface Props {
  url: string;
  name: string;
}

type Point = { x: number; y: number };
type SafariGesture = Event & { clientX: number; clientY: number; scale: number };
const distance = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.y - b.y);
const midpoint = (a: Point, b: Point) => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 });
const clampZoom = (value: number) => Math.max(1, Math.min(4, value));

export default function ChatPdfViewer({ url, name }: Props) {
  const [pdf, setPdf] = useState<PDFDocumentProxy>();
  const [page, setPage] = useState(1);
  const [error, setError] = useState(false);
  const [zoom, setZoom] = useState(1);
  const [size, setSize] = useState({ width: 0, height: 0 });
  const [shape, setShape] = useState<{ page: number; width: number; height: number }>();
  const host = useRef<HTMLDivElement>(null);
  const viewport = useRef<HTMLDivElement>(null);
  const pointers = useRef(new Map<number, Point>());
  const gesture = useRef<{ start: Point; last: Point; at: number; multi: boolean; pinch?: { distance: number; zoom: number } } | undefined>(undefined);
  const lastTouch = useRef(-Infinity);
  const tap = useRef<{ point: Point; at: number } | undefined>(undefined);
  const anchor = useRef<{ page: Point; view: Point } | undefined>(undefined);
  const currentShape = shape?.page === page ? shape : undefined;
  const scale = currentShape ? Math.min(size.width / currentShape.width, size.height / currentShape.height) * zoom : 0;
  const width = currentShape ? currentShape.width * scale : 0;
  const height = currentShape ? currentShape.height * scale : 0;

  useEffect(() => {
    const element = viewport.current!;
    const observer = new ResizeObserver(([entry]) => setSize({ width: entry.contentRect.width, height: entry.contentRect.height }));
    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    let task: PDFDocumentLoadingTask | undefined;
    void (async () => {
      const [source, { loadPdf }] = await Promise.all([
        fetch(url, { signal: controller.signal }).then((response) => response.arrayBuffer()),
        import("#lib/pdf-render"),
      ]);
      if (controller.signal.aborted) return;
      task = loadPdf(source);
      const document = await task.promise;
      if (!controller.signal.aborted) setPdf(document);
    })().catch(() => { if (!controller.signal.aborted) setError(true); });
    return () => {
      controller.abort();
      void task?.destroy().catch(() => {});
    };
  }, [url]);

  useEffect(() => {
    if (!pdf) return;
    let cancelled = false;
    void pdf.getPage(page).then((source) => {
      const { width, height } = source.getViewport({ scale: 1 });
      if (!(width > 0 && height > 0 && Number.isFinite(width + height))) throw new Error("Invalid PDF page size");
      if (!cancelled) setShape({ page, width, height });
    }).catch(() => { if (!cancelled) setError(true); });
    return () => { cancelled = true; };
  }, [pdf, page]);

  useEffect(() => {
    if (!pdf || !width || !height) return;
    const controller = new AbortController();
    // Keep the last raster visible during a gesture and redraw at the resulting display scale.
    const element = host.current!;
    const timer = window.setTimeout(() => {
      const canvas = document.createElement("canvas");
      canvas.setAttribute("role", "img");
      canvas.setAttribute("aria-label", t("chats.documentPage", { file: name, position: page }));
      const density = Math.min(window.devicePixelRatio || 1, 8192 / Math.max(width, height), Math.sqrt(16_000_000 / (width * height)));
      void import("#lib/pdf-render").then(({ renderPdfPage }) =>
        renderPdfPage(pdf, page, canvas, Math.max(width, height) * density, controller.signal))
        .then(() => { if (!controller.signal.aborted) element.replaceChildren(canvas); })
        .catch(() => { if (!controller.signal.aborted) setError(true); });
    }, element.firstChild ? 90 : 0);
    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [pdf, page, name, width, height]);

  useLayoutEffect(() => {
    const view = viewport.current;
    const saved = anchor.current;
    if (!view || !saved) return;
    anchor.current = undefined;
    view.scrollLeft = Math.max(0, saved.page.x * width + Math.max(0, (view.clientWidth - width) / 2) - saved.view.x);
    view.scrollTop = Math.max(0, saved.page.y * height + Math.max(0, (view.clientHeight - height) / 2) - saved.view.y);
  }, [width, height]);

  function turn(offset: number) {
    if (!pdf || page + offset < 1 || page + offset > pdf.numPages) return;
    tap.current = undefined;
    anchor.current = undefined;
    viewport.current?.scrollTo(0, 0);
    setError(false);
    setZoom(1);
    setPage(page + offset);
  }

  function zoomAt(value: number, from: Point, to = from) {
    const next = clampZoom(value);
    const view = viewport.current;
    if (!view || !host.current || !width || !height) return;
    if (zoom === next) {
      view.scrollBy(from.x - to.x, from.y - to.y);
      return;
    }
    const bounds = host.current.getBoundingClientRect();
    const frame = view.getBoundingClientRect();
    anchor.current = {
      page: { x: (from.x - bounds.left) / width, y: (from.y - bounds.top) / height },
      view: { x: to.x - frame.left, y: to.y - frame.top },
    };
    setZoom(next);
  }

  const handleTrackpad = useEffectEvent((event: Event, previousScale: number) => {
    if (!currentShape || pointers.current.size) return;
    if (event.type === "wheel") {
      const wheel = event as WheelEvent;
      if (!wheel.ctrlKey) return;
      wheel.preventDefault();
      zoomAt(zoom * Math.exp(-wheel.deltaY * 0.01), { x: wheel.clientX, y: wheel.clientY });
    } else {
      const gesture = event as SafariGesture;
      gesture.preventDefault();
      if (gesture.type === "gesturechange" && previousScale > 0) {
        zoomAt(zoom * gesture.scale / previousScale, { x: gesture.clientX, y: gesture.clientY });
      }
    }
  });

  useEffect(() => {
    const view = viewport.current!;
    let trackpadScale = 1;
    const onWheel = (event: WheelEvent) => handleTrackpad(event, 1);
    const onGesture = (event: Event) => {
      handleTrackpad(event, trackpadScale);
      trackpadScale = (event as SafariGesture).scale;
    };
    view.addEventListener("wheel", onWheel, { passive: false });
    view.addEventListener("gesturestart", onGesture, { passive: false });
    view.addEventListener("gesturechange", onGesture, { passive: false });
    return () => {
      view.removeEventListener("wheel", onWheel);
      view.removeEventListener("gesturestart", onGesture);
      view.removeEventListener("gesturechange", onGesture);
    };
  }, []);

  function down(event: PointerEvent<HTMLDivElement>) {
    if (event.button !== 0 || !currentShape || pointers.current.size === 2) return;
    const point = { x: event.clientX, y: event.clientY };
    pointers.current.set(event.pointerId, point);
    event.currentTarget.setPointerCapture(event.pointerId);
    if (pointers.current.size === 1) {
      gesture.current = { start: point, last: point, at: event.timeStamp, multi: false };
    } else if (gesture.current) {
      const [a, b] = [...pointers.current.values()];
      gesture.current.multi = true;
      gesture.current.pinch = { distance: Math.max(1, distance(a, b)), zoom };
      tap.current = undefined;
    }
  }

  function move(event: PointerEvent<HTMLDivElement>) {
    const active = gesture.current;
    if (!active || !pointers.current.has(event.pointerId)) return;
    const before = [...pointers.current.values()];
    const point = { x: event.clientX, y: event.clientY };
    pointers.current.set(event.pointerId, point);
    if (active.pinch && before.length === 2) {
      const [a, b] = [...pointers.current.values()];
      zoomAt(active.pinch.zoom * distance(a, b) / active.pinch.distance, midpoint(before[0], before[1]), midpoint(a, b));
    } else if (zoom > 1) {
      event.currentTarget.scrollBy(active.last.x - point.x, active.last.y - point.y);
    }
    active.last = point;
  }

  function end(event: PointerEvent<HTMLDivElement>) {
    if (event.pointerType === "touch") lastTouch.current = event.timeStamp;
    if (!pointers.current.delete(event.pointerId) || !gesture.current) return;
    const active = gesture.current;
    active.pinch = undefined;
    if (pointers.current.size) {
      active.last = [...pointers.current.values()][0];
      return;
    }
    gesture.current = undefined;
    if (active.multi || event.type !== "pointerup") return;
    const point = { x: event.clientX, y: event.clientY };
    const delta = point.x - active.start.x;
    if (zoom === 1 && Math.abs(delta) > 48 && Math.abs(delta) > Math.abs(point.y - active.start.y) * 1.4) {
      turn(delta < 0 ? 1 : -1);
    } else if (event.pointerType === "touch" && distance(point, active.start) < 14 && event.timeStamp - active.at < 280) {
      if (tap.current && event.timeStamp - tap.current.at < 320 && distance(point, tap.current.point) < 32) {
        zoomAt(zoom === 1 ? 2 : 1, point);
        tap.current = undefined;
      } else {
        tap.current = { point, at: event.timeStamp };
      }
    }
  }

  return (
    <section className="cmv-pdf" data-component="ChatPdfViewer" aria-label={name}>
      <div className="cmv-pdf-scroll" ref={viewport}
        onPointerDown={down} onPointerMove={move} onPointerUp={end} onPointerCancel={end} onLostPointerCapture={end}
        onDoubleClick={(event) => {
          if (event.timeStamp - lastTouch.current < 400) return;
          zoomAt(zoom === 1 ? 2 : 1, { x: event.clientX, y: event.clientY });
        }}
        onKeyDown={(event) => {
          if (zoom !== 1 || (event.key !== "ArrowLeft" && event.key !== "ArrowRight")) return;
          event.preventDefault();
          turn(event.key === "ArrowLeft" ? -1 : 1);
        }}
        tabIndex={0} role="group" aria-label={name} data-zoomed={zoom > 1}>
        {currentShape && !error ? <div key={page} className="cmv-pdf-raster" ref={host} style={{ width, height }} /> : (
          <p role="status">{error ? t("chats.pdfPageError") : t("chats.openingPdf")}</p>
        )}
      </div>
      {pdf && pdf.numPages > 1 && (
        <div className="cmv-pdf-controls" role="group" aria-label={t("chats.a11yPdfPages")}>
          {[-1, 0, 1].map((offset) => {
            if (!offset) return <span key={0} aria-live="polite" aria-label={t("chats.documentPageOf", { position: page, total: pdf.numPages })}>{page} / {pdf.numPages}</span>;
            const previous = offset < 0;
            const label = previous ? t("chats.previousPage") : t("chats.nextPage");
            return (
              <button key={offset} type="button" className="button" onClick={() => turn(offset)}
                disabled={previous ? page === 1 : page === pdf.numPages} aria-label={label} title={label}>
                <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                  <path d={previous ? "m12 5-7 7 7 7M5 12h14" : "m12 5 7 7-7 7M19 12H5"} />
                </svg>
              </button>
            );
          })}
        </div>
      )}
    </section>
  );
}
