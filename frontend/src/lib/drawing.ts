import { t } from "#lib/i18n";

export interface InkPoint { x: number; y: number }
export interface InkStroke { color: string; width: number; points: InkPoint[] }
/** Ink colours: message key of the name (translated at render) and value. */
export const INK_COLORS = [
  ["drawing.colorBlack", "#151515"], ["drawing.colorWhite", "#ffffff"], ["drawing.colorRed", "#e32f49"],
  ["drawing.colorYellow", "#e7a917"], ["drawing.colorGreen", "#198a57"], ["drawing.colorBlue", "#2675e6"],
] as const;
export const INK_WIDTH = 0.012;

const distance = (a: InkPoint, b: InkPoint) => Math.hypot(a.x - b.x, a.y - b.y);
const mix = (a: InkPoint, b: InkPoint, t: number): InkPoint => ({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });

export function segmentDistance(p: InkPoint, a: InkPoint, b: InkPoint): number {
  const x = b.x - a.x, y = b.y - a.y;
  const length = x * x + y * y;
  const t = length ? Math.max(0, Math.min(1, ((p.x - a.x) * x + (p.y - a.y) * y) / length)) : 0;
  return distance(p, mix(a, b, t));
}

function simplify(points: InkPoint[], tolerance: number): InkPoint[] {
  const start = points[0], end = points[points.length - 1];
  let far = tolerance, split = 0;
  for (let i = 1; i < points.length - 1; i++) {
    const d = segmentDistance(points[i], start, end);
    if (d > far) { far = d; split = i; }
  }
  return split ? [...simplify(points.slice(0, split + 1), tolerance).slice(0, -1), ...simplify(points.slice(split), tolerance)] : [start, end];
}

/** Correct clear, single-stroke shapes in screen pixels and leave ambiguous ink alone. */
export function correctShape(points: InkPoint[]): InkPoint[] {
  if (points.length < 3) return points;
  const start = points[0], end = points[points.length - 1];
  const xs = points.map(({ x }) => x), ys = points.map(({ y }) => y);
  const x = Math.min(...xs), y = Math.min(...ys);
  const w = Math.max(...xs) - x, h = Math.max(...ys) - y;
  const size = Math.hypot(w, h);
  if (size < 22) return points;
  const length = points.slice(1).reduce((total, point, i) => total + distance(points[i], point), 0);
  const gap = distance(start, end);
  if (gap / length > 0.91 && points.every((p) => segmentDistance(p, start, end) <= Math.max(2, gap * 0.045))) {
    const to = { ...end };
    if (Math.abs(end.x - start.x) < gap * 0.09) to.x = start.x;
    if (Math.abs(end.y - start.y) < gap * 0.09) to.y = start.y;
    return [start, to];
  }

  if (gap < size * 0.24 && Math.min(w, h) > 16 && length > size * 1.8 && length < size * 3.6) {
    const cx = x + w / 2, cy = y + h / 2;
    const ring = Array.from({ length: 72 }, (_, i) => {
      const t = i * Math.PI / 36;
      return { x: cx + Math.cos(t) * w / 2, y: cy + Math.sin(t) * h / 2 };
    });
    const corners = [{ x, y }, { x: x + w, y }, { x: x + w, y: y + h }, { x, y: y + h }];
    const boxError = points.reduce((sum, p) => sum + Math.min(p.x - x, x + w - p.x, p.y - y, y + h - p.y), 0) / points.length;
    const ellipseError = points.reduce((sum, p) => sum + Math.abs(Math.hypot((p.x - cx) * 2 / w, (p.y - cy) * 2 / h) - 1), 0) / points.length;
    if (boxError / Math.min(w, h) < 0.055 && corners.every((c) => points.some((p) => distance(p, c) < size * 0.10))) return [...corners, corners[0]];
    if (ellipseError < 0.14) {
      if (Math.min(w, h) / Math.max(w, h) > 0.82) {
        const radius = (w + h) / 4;
        const circle = ring.map((p) => ({ x: cx + (p.x - cx) * 2 * radius / w, y: cy + (p.y - cy) * 2 * radius / h }));
        return [...circle, circle[0]];
      }
      return [...ring, ring[0]];
    }
  }

  // Draw the shaft, then trace both wings of the arrowhead through the tip.
  const path = simplify(points, size * 0.045);
  if (path.length === 5 && distance(path[1], path[3]) < size * 0.13) {
    const tip = mix(path[1], path[3], 0.5);
    const shaft = distance(start, tip);
    if (shaft < size * 0.72) return points;
    const dx = (tip.x - start.x) / shaft, dy = (tip.y - start.y) / shaft;
    const wings = [path[2], path[4]].map((p) => ({
      back: (tip.x - p.x) * dx + (tip.y - p.y) * dy,
      side: (p.x - tip.x) * -dy + (p.y - tip.y) * dx,
    }));
    if (wings.every(({ back, side }) => back > shaft * 0.08 && back < shaft * 0.45 && Math.abs(side) > shaft * 0.07)
        && wings[0].side * wings[1].side < 0) {
      const back = (wings[0].back + wings[1].back) / 2, side = (Math.abs(wings[0].side) + Math.abs(wings[1].side)) / 2;
      const wing = (sign: number) => ({ x: tip.x - back * dx - sign * side * dy, y: tip.y - back * dy + sign * side * dx });
      return [start, tip, wing(1), tip, wing(-1)];
    }
  }
  return points;
}

export function paintInk(context: CanvasRenderingContext2D, strokes: InkStroke[], width: number, height: number) {
  context.lineCap = "round";
  context.lineJoin = "round";
  for (const stroke of strokes) {
    const [start, ...points] = stroke.points;
    if (!start) continue;
    context.beginPath();
    context.strokeStyle = stroke.color;
    context.lineWidth = stroke.width * Math.min(width, height);
    context.moveTo(start.x * width, start.y * height);
    if (!points.length) context.lineTo(start.x * width + 0.01, start.y * height);
    for (const point of points) context.lineTo(point.x * width, point.y * height);
    context.stroke();
  }
}

/** Drawing data travels through the attachment pipeline separately from image bytes. */
export interface DrawingVectors { version: 1; strokes: InkStroke[] }
const vectors = new WeakMap<Blob, DrawingVectors>();
export const drawingOf = (image: Blob) => vectors.get(image);
export function withDrawing<T extends Blob>(image: T, strokes: InkStroke[]): T {
  if (strokes.length) vectors.set(image, { version: 1, strokes });
  return image;
}

export async function exportSketch(strokes: InkStroke[]): Promise<File> {
  const canvas = Object.assign(document.createElement("canvas"), { width: 1440, height: 1080 });
  const context = canvas.getContext("2d");
  if (!context) throw new Error(t("drawing.unavailable"));
  context.fillStyle = "#fff";
  context.fillRect(0, 0, canvas.width, canvas.height);
  paintInk(context, strokes, canvas.width, canvas.height);
  const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/png"));
  if (!blob) throw new Error(t("drawing.saveFailed"));
  return withDrawing(new File([blob], "Sketch.png", { type: blob.type }), strokes);
}
