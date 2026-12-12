import { expect } from "@playwright/test";

async function draw(page, points) {
  const box = await page.getByRole("group", { name: "Drawing canvas" }).boundingBox();
  const move = ([x, y], steps = 1) => page.mouse.move(box.x + x * box.width, box.y + y * box.height, { steps });
  await move(points[0]);
  await page.mouse.down();
  for (const point of points.slice(1)) await move(point, 6);
  await page.mouse.up();
}

export default async function steps(page, { caption, checkpoint }) {
  const form = page.getByRole("form", { name: "Create a post" });
  const canvas = page.getByRole("group", { name: "Drawing canvas" });
  await form.getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Add a sketch", exact: true }).click();
  const width = page.getByRole("button", { name: "Thick pen" });
  await page.getByRole("button", { name: "Blue", exact: true }).click();
  await width.click();
  await expect(width).toHaveAttribute("aria-pressed", "true");
  await draw(page, [[.2,.25],[.72,.25],[.71,.69],[.2,.68],[.2,.25]]);
  const outline = canvas.locator("polyline");
  await expect(outline).toHaveAttribute("points", /^\S+( \S+){4}$/);
  expect(Number(await outline.getAttribute("stroke-width"))).toBeCloseTo(25.92);
  caption("The thick blue pen keeps its width when the outline snaps into a rectangle.");
  await checkpoint("pen-width");

  const box = await canvas.boundingBox();
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  const session = await page.context().newCDPSession(page);
  const pair = (radius, dx = 0, dy = 0) => [
    { x: x + dx - radius, y: y + dy, id: 1 }, { x: x + dx + radius, y: y + dy, id: 2 },
  ];
  await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: pair(30) });
  for (let radius = 35; radius <= 60; radius += 5) {
    await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: pair(radius) });
  }
  for (let offset = 5; offset <= 35; offset += 5) {
    await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: pair(60, offset, offset / 2) });
  }
  await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await session.detach();
  await expect(canvas).toHaveAttribute("data-zoom", "2.00");
  await expect(outline).toHaveCount(1);
  caption("Pinch to zoom and move two fingers together to pan without leaving an extra stroke.");
  await checkpoint("zoomed");

  await page.getByRole("button", { name: "Thin pen" }).click();
  await draw(page, [[.35,.39],[.57,.47],[.72,.54]]);
  await expect(outline).toHaveCount(2);
  expect(Number(await outline.last().getAttribute("stroke-width"))).toBeCloseTo(5.4);
  await page.getByRole("button", { name: "Fit canvas to screen" }).click();
  await expect(canvas).toHaveAttribute("data-zoom", "1.00");
  await expect(outline).toHaveCount(2);
  caption("Fit to screen returns to the full canvas with both strokes aligned.");
  await checkpoint("fitted");
  await page.getByRole("button", { name: "Add sketch", exact: true }).click();
  await expect(form.getByAltText("Photo preview")).toHaveCount(1);
}
