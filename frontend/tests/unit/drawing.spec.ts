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
