import { expect, test } from "@playwright/test";
import { correctShape, type InkPoint } from "../../src/lib/drawing";
import strokes from "../../../tests/fixtures/drawing-strokes.json" with { type: "json" };

function fittedShape(input: InkPoint[], fitted: InkPoint[]) {
  if (input === fitted) return "freehand";
  if (fitted.length === 2) return "line";
  if (fitted.length === 4) return "triangle";
  if (fitted.length === 73) {
    const center = { x: (fitted[0].x + fitted[36].x) / 2, y: (fitted[0].y + fitted[36].y) / 2 };
    const radius = (i: number) => Math.hypot(fitted[i].x - center.x, fitted[i].y - center.y);
    return Math.abs(radius(0) - radius(18)) < 0.001 ? "circle" : "ellipse";
  }
  if (fitted[1] === fitted[3]) return "arrow";
  if (fitted.length === 5) {
    const [a, b, c] = fitted;
    expect((b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)).toBeCloseTo(0, 5);
    return Math.abs(Math.hypot(b.x - a.x, b.y - a.y) - Math.hypot(c.x - b.x, c.y - b.y)) < 0.001
      ? "square" : "rectangle";
  }
  return "unknown";
}

test("corrects at least 95% of uneven stroke traces and preserves unrelated ink", () => {
  const failures = [];
  for (const { name, shape, points } of strokes) {
    const fit = correctShape(points);
    const actual = fittedShape(points, fit);
    if (shape === "freehand") expect(actual, name).toBe(shape);
    else if (actual !== shape) failures.push(`${name}: expected ${shape}, got ${actual}`);
  }
  const labeled = strokes.filter(({ shape }) => shape !== "freehand").length;
  console.log(`Shape correction: ${labeled - failures.length}/${labeled} fitted, ${strokes.length - labeled}/${strokes.length - labeled} freehand preserved`);
  expect(failures.length, failures.join("\n")).toBeLessThanOrEqual(Math.floor(labeled * 0.05));
});

function rotated(points: InkPoint[], degrees: number) {
  const angle = degrees * Math.PI / 180;
  return points.map(({ x, y }) => ({ x: x * Math.cos(angle) - y * Math.sin(angle), y: x * Math.sin(angle) + y * Math.cos(angle) }));
}

const heading = ([a, b]: InkPoint[]) => Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI;

test("straight lines snap to horizontal, diagonal and vertical in either direction", () => {
  const line = [{ x: 0, y: 0 }, { x: 100, y: 0 }];
  for (const [angle, expected] of [[-8, 0], [38, 45], [-52, -45], [97, 90], [173, 180], [13, 13], [32, 32], [76, 76]]) {
    const fitted = correctShape(rotated(line, angle));
    expect(Math.abs(heading(fitted)), `angle ${angle}`).toBeCloseTo(Math.abs(expected), 8);
    expect(Math.hypot(fitted[1].x - fitted[0].x, fitted[1].y - fitted[0].y)).toBeCloseTo(100, 8);
  }
});

test("recognized rectangles snap near the axes and stay rotated beyond the tolerance", () => {
  const rectangle = [{ x: 0, y: 0 }, { x: 120, y: 0 }, { x: 120, y: 75 }, { x: 0, y: 75 }, { x: 0, y: 0 }];
  for (const angle of [-8, 8, 98, 18]) {
    const fitted = correctShape(rotated(rectangle, angle));
    expect(fitted).toHaveLength(5);
    expect(fitted[0]).toEqual(fitted[4]);
    for (let i = 0; i < 4; i++) {
      const { x, y } = fitted[i];
      const next = fitted[i + 1];
      if (angle === 18) expect(Math.min(Math.abs(next.x - x), Math.abs(next.y - y))).toBeGreaterThan(10);
      else expect(x === next.x || y === next.y).toBe(true);
    }
  }
});

test("recognized triangles align their near-horizontal and near-vertical edges", () => {
  const triangle = [{ x: 0, y: 0 }, { x: 110, y: 0 }, { x: 0, y: 95 }, { x: 0, y: 0 }];
  const fitted = correctShape(rotated(triangle, -7));
  expect(fitted).toHaveLength(4);
  expect(fitted.slice(1).some((p, i) => p.x === fitted[i].x)).toBe(true);
  expect(fitted.slice(1).some((p, i) => p.y === fitted[i].y)).toBe(true);
});
