import { t } from "#lib/i18n";

export interface InkPoint { x: number; y: number }
export interface InkStroke { color: string; width: number; points: InkPoint[] }
/** Ink colours: message key of the name (translated at render) and value. */
export const INK_COLORS = [
  ["drawing.colorBlack", "#151515"], ["drawing.colorWhite", "#ffffff"], ["drawing.colorRed", "#e32f49"],
  ["drawing.colorYellow", "#e7a917"], ["drawing.colorGreen", "#198a57"], ["drawing.colorBlue", "#2675e6"],
] as const;
export const INK_WIDTH = 0.012;
export const SKETCH_WIDTHS = [
  ["drawing.penThin", 0.005, 6],
  ["drawing.penMedium", INK_WIDTH, 12],
  ["drawing.penThick", 0.024, 20],
] as const;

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

function resample(points: InkPoint[], count: number): InkPoint[] {
  const lengths = [0];
  for (let i = 1; i < points.length; i++) lengths.push(lengths[i - 1] + distance(points[i - 1], points[i]));
  const total = lengths[lengths.length - 1];
  let segment = 1;
  return Array.from({ length: count }, (_, i) => {
    const target = total * i / (count - 1);
    while (segment < lengths.length - 1 && lengths[segment] < target) segment++;
    const span = lengths[segment] - lengths[segment - 1];
    return mix(points[segment - 1], points[segment], span ? (target - lengths[segment - 1]) / span : 0);
  });
}

const dot = (a: InkPoint, b: InkPoint) => a.x * b.x + a.y * b.y;
const minus = (a: InkPoint, b: InkPoint) => ({ x: a.x - b.x, y: a.y - b.y });
const turn = (a: InkPoint, b: InkPoint, c: InkPoint) => {
  const u = minus(b, a), v = minus(c, b);
  return Math.atan2(u.x * v.y - u.y * v.x, dot(u, v));
};

const snapTolerance = Math.PI / 18; // 10°
const compass = [
  { x: 1, y: 0 }, { x: Math.SQRT1_2, y: Math.SQRT1_2 },
  { x: 0, y: 1 }, { x: -Math.SQRT1_2, y: Math.SQRT1_2 },
  { x: -1, y: 0 }, { x: -Math.SQRT1_2, y: -Math.SQRT1_2 },
  { x: 0, y: -1 }, { x: Math.SQRT1_2, y: -Math.SQRT1_2 },
];

function snappedDirection(angle: number, diagonals = false): InkPoint | undefined {
  const step = diagonals ? Math.PI / 4 : Math.PI / 2;
  const nearest = Math.round(angle / step);
  if (Math.abs(angle - nearest * step) > snapTolerance) return;
  return compass[(nearest * (diagonals ? 1 : 2) + 8) % 8];
}

function line(samples: InkPoint[], gap: number, length: number): InkPoint[] | undefined {
  if (gap / length < 0.76) return;
  const start = samples[0], end = samples[samples.length - 1];
  const errors = samples.map((p) => segmentDistance(p, start, end));
  if (Math.max(...errors) > Math.max(3, gap * 0.067) ||
      errors.reduce((a, b) => a + b, 0) / errors.length > Math.max(1.6, gap * 0.036)) return;
  const direction = snappedDirection(Math.atan2(end.y - start.y, end.x - start.x), true);
  if (!direction) return [start, end];
  const middle = mix(start, end, 0.5);
  const dx = direction.x * gap / 2, dy = direction.y * gap / 2;
  return [{ x: middle.x - dx, y: middle.y - dy }, { x: middle.x + dx, y: middle.y + dy }];
}

function polygon(ring: InkPoint[], size: number): InkPoint[] | undefined {
  const n = ring.length;
  const bends = ring.map((b, i) => Math.abs(turn(ring[(i + n - 4) % n], b, ring[(i + 4) % n])));
  const start = bends.indexOf(Math.max(...bends));
  const cyclic = [...ring.slice(start), ...ring.slice(0, start + 1)];
  const corners = simplify(cyclic, Math.max(2, size * 0.073)).slice(0, -1);
  // A rounded corner can contribute two nearby vertices. Extend the incoming and
  // outgoing edges to find the point a sharp corner would have reached.
  for (let pass = 0; pass < 2 && corners.length > 3; pass++) {
    const count = corners.length;
    const at = (i: number) => corners[(i + count) % count];
    const weak = corners.findIndex((p, i) => Math.abs(turn(at(i - 1), p, at(i + 1))) < 0.48);
    if (weak >= 0) { corners.splice(weak, 1); continue; }
    const short = corners.findIndex((p, i) => distance(p, at(i + 1)) < size * 0.18);
    if (short < 0) break;
    const a = at(short), b = at(short + 1);
    const u = minus(a, at(short - 1)), v = minus(at(short + 2), b);
    const cross = (p: InkPoint, q: InkPoint) => p.x * q.y - p.y * q.x;
    const det = cross(u, v);
    if (Math.abs(det) < 1e-6) break;
    const along = cross(minus(b, a), v) / det;
    const corner = { x: a.x + along * u.x, y: a.y + along * u.y };
    if (distance(corner, a) > size * 0.18 || distance(corner, b) > size * 0.18) break;
    corners[short] = corner;
    corners.splice((short + 1) % count, 1);
  }
  if (corners.length !== 3 && corners.length !== 4) return;
  const angles = corners.map((p, i) => turn(corners[(i + corners.length - 1) % corners.length], p, corners[(i + 1) % corners.length]));
  if (corners.some((p, i) => distance(p, corners[(i + 1) % corners.length]) < size * 0.18) ||
      !angles.every((angle) => Math.sign(angle) === Math.sign(angles[0]) && Math.abs(angle) > 0.52 && Math.abs(angle) < 2.85)) return;
  if (corners.length === 3) {
    const fitted = corners.map((p) => ({ ...p }));
    corners.forEach((start, i) => {
      const j = (i + 1) % corners.length, end = corners[j];
      const direction = snappedDirection(Math.atan2(end.y - start.y, end.x - start.x));
      if (direction?.x === 0) fitted[i].x = fitted[j].x = (start.x + end.x) / 2;
      if (direction?.y === 0) fitted[i].y = fitted[j].y = (start.y + end.y) / 2;
    });
    return [...fitted, fitted[0]];
  }
  if (angles.some((angle) => Math.abs(Math.abs(angle) - Math.PI / 2) > 0.43)) return;

  // Average opposite edges, then use perpendicular axes for all four fitted corners.
  const [a, b, c, d] = corners;
  const u = mix(minus(b, a), minus(c, d), 0.5), v = mix(minus(d, a), minus(c, b), 0.5);
  const handedness = Math.sign(angles[0]);
  const theta = Math.atan2(u.y - handedness * v.x, u.x + handedness * v.y);
  const x = snappedDirection(theta) ?? { x: Math.cos(theta), y: Math.sin(theta) };
  const y = { x: -handedness * x.y, y: handedness * x.x };
  let halfWidth = dot(u, x) / 2, halfHeight = dot(v, y) / 2;
  if (Math.min(halfWidth, halfHeight) / Math.max(halfWidth, halfHeight) > 0.88) {
    halfWidth = halfHeight = (halfWidth + halfHeight) / 2;
  }
  const center = mix(mix(a, c, 0.5), mix(b, d, 0.5), 0.5);
  const fitted = [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => ({
    x: center.x + i * halfWidth * x.x + j * halfHeight * y.x,
    y: center.y + i * halfWidth * x.y + j * halfHeight * y.y,
  }));
  return [...fitted, fitted[0]];
}

function ellipse(ring: InkPoint[]): InkPoint[] | undefined {
  let best: { error: number; x: InkPoint; y: InkPoint; cx: number; cy: number; rx: number; ry: number } | undefined;
  for (let i = 0; i < 36; i++) {
    const theta = i * Math.PI / 72;
    const x = { x: Math.cos(theta), y: Math.sin(theta) }, y = { x: -x.y, y: x.x };
    const xs = ring.map((p) => dot(p, x)), ys = ring.map((p) => dot(p, y));
    const l = Math.min(...xs), r = Math.max(...xs), t = Math.min(...ys), b = Math.max(...ys);
    const cx = (l + r) / 2, cy = (t + b) / 2, rx = (r - l) / 2, ry = (b - t) / 2;
    if (Math.min(rx, ry) < 6 || Math.min(rx, ry) / Math.max(rx, ry) < 0.22) continue;
    const radii = xs.map((px, j) => Math.hypot((px - cx) / rx, (ys[j] - cy) / ry));
    const error = radii.reduce((sum, radius) => sum + Math.abs(radius - 1), 0) / ring.length;
    if (error <= 0.115 && Math.min(...radii) > 0.68 && (!best || error < best.error)) best = { error, x, y, cx, cy, rx, ry };
  }
  if (!best) return;
  const { x, y, cx, cy } = best;
  let { rx, ry } = best;
  if (Math.min(rx, ry) / Math.max(rx, ry) > 0.84) rx = ry = (rx + ry) / 2;
  const fitted = Array.from({ length: 72 }, (_, i) => {
    const angle = i * Math.PI / 36;
    const u = cx + rx * Math.cos(angle), v = cy + ry * Math.sin(angle);
    return { x: u * x.x + v * y.x, y: u * x.y + v * y.y };
  });
  return [...fitted, fitted[0]];
}

function arrow(samples: InkPoint[], size: number): InkPoint[] | undefined {
  // The one-stroke gesture traces the shaft, a wing, the tip again, then the second wing.
  const path = simplify(samples, Math.max(2, size * 0.04));
  if (path.length !== 5 || distance(path[1], path[3]) > size * 0.16) return;
  const start = path[0], tip = mix(path[1], path[3], 0.5);
  const shaft = distance(start, tip);
  if (shaft < size * 0.72) return;
  const dx = (tip.x - start.x) / shaft, dy = (tip.y - start.y) / shaft;
  const wings = [path[2], path[4]].map((p) => ({
    back: (tip.x - p.x) * dx + (tip.y - p.y) * dy,
    side: (p.x - tip.x) * -dy + (p.y - tip.y) * dx,
  }));
  if (!wings.every(({ back, side }) => back > shaft * 0.06 && back < shaft * 0.48 &&
    Math.abs(side) > shaft * 0.06 && Math.abs(side) < shaft * 0.42) || wings[0].side * wings[1].side >= 0) return;
  const back = (wings[0].back + wings[1].back) / 2, side = (Math.abs(wings[0].side) + Math.abs(wings[1].side)) / 2;
  const axis = snappedDirection(Math.atan2(dy, dx));
  const direction = axis ?? { x: dx, y: dy };
  const middle = mix(start, tip, 0.5);
  const tail = axis ? { x: middle.x - axis.x * shaft / 2, y: middle.y - axis.y * shaft / 2 } : start;
  const head = axis ? { x: middle.x + axis.x * shaft / 2, y: middle.y + axis.y * shaft / 2 } : tip;
  const wing = (sign: number) => ({
    x: head.x - back * direction.x - sign * side * direction.y,
    y: head.y - back * direction.y + sign * side * direction.x,
  });
  return [tail, head, wing(1), head, wing(-1)];
}

/** Fit one stroke in display coordinates. Return the original ink when no fit is close. */
export function correctShape(points: InkPoint[]): InkPoint[] {
  if (points.length < 2) return points;
  const xs = points.map((p) => p.x), ys = points.map((p) => p.y);
  const size = Math.hypot(Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys));
  if (size < 20) return points;
  const samples = resample(points, 65);
  const length = samples.slice(1).reduce((sum, p, i) => sum + distance(p, samples[i]), 0);
  const gap = distance(samples[0], samples[64]);
  const straight = line(samples, gap, length);
  if (straight) return straight;

  // Search near the seam for a clean join when either end overshoots it.
  let first = 0, last = 64, join = gap;
  for (let i = 0; i <= 5; i++) {
    for (let j = 59; j <= 64; j++) {
      const candidate = distance(samples[i], samples[j]);
      if (candidate + size * 0.025 < join) { first = i; last = j; join = candidate; }
    }
  }
  if (gap <= size * 0.37 && join <= size * 0.17 && length > size * 1.65 && length < size * 4.25) {
    const path = samples.slice(first, last + 1);
    const ring = resample([...path, path[0]], 65).slice(0, -1);
    const winding = ring.reduce((sum, p, i) => sum + turn(ring[(i + 63) % 64], p, ring[(i + 1) % 64]), 0);
    if (Math.abs(Math.abs(winding) - 2 * Math.PI) < 0.1) return polygon(ring, size) ?? ellipse(ring) ?? points;
  }
  return arrow(samples, size) ?? points;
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
