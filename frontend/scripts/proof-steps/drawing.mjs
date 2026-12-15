import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint }) {
  const canvas = page.getByRole("group", { name: "Drawing canvas" });
  const form = page.getByRole("form", { name: "Create a post" });
  const isPreview = new URL(page.url()).pathname.startsWith("/dev/preview/");
  if (!isPreview) {
    await form.getByRole("button", { name: "Add", exact: true }).click();
    await page.getByRole("button", { name: "Add a sketch", exact: true }).click();
  }
  await expect(canvas).toBeVisible();
  const paper = await canvas.locator(".drawing-paper").boundingBox();
  const move = ([x, y], steps = 1) => page.mouse.move(paper.x + x * paper.width, paper.y + y * paper.height, { steps });
  await page.getByRole("button", { name: "Blue", exact: true }).click();
  await page.getByRole("button", { name: "Thick pen" }).click();
  await move([.23, .25]);
  await page.mouse.down();
  for (const point of [[.72, .32], [.68, .69], [.19, .62], [.23, .25]]) await move(point, 8);
  await page.mouse.up();
  const outline = canvas.locator("polyline");
  await expect(outline).toHaveAttribute("points", /^\S+( \S+){4}$/);
  const points = (await outline.getAttribute("points")).split(" ").map((pair) => pair.split(","));
  expect(points.slice(1).every(([x, y], i) => x === points[i][0] || y === points[i][1])).toBe(true);
  caption("The slightly tilted stroke snaps to an axis-aligned rectangle.");
  await checkpoint("snapped");

  const box = await canvas.boundingBox();
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  const session = await page.context().newCDPSession(page);
  const pair = (radius, dx = 0, dy = 0) => [
    { x: x + dx - radius, y: y + dy, id: 1 }, { x: x + dx + radius, y: y + dy, id: 2 },
  ];
  await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: pair(30) });
  for (let radius = 35; radius <= 90; radius += 5) {
    await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: pair(radius) });
  }
  for (let offset = 5; offset <= 35; offset += 5) {
    await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: pair(90, offset, offset / 2) });
  }
  await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await session.detach();
  await expect(canvas).toHaveAttribute("data-zoom", "3.00");
  const zoom = page.getByRole("button", { name: "300%" });
  await expect(zoom).toBeVisible();
  await expect(outline).toHaveCount(1);
  caption("Pinching enlarges the paper across the stage. Two fingers pan the drawing.");
  await checkpoint("zoomed");

  await zoom.click();
  await expect(canvas).toHaveAttribute("data-zoom", "1.00");
  await expect(page.getByRole("button", { name: "100%" })).toBeVisible();
  caption("Tapping the percentage fits the original paper back on screen.");
  await checkpoint("fitted");
  await expect(page.locator(".drawing-zoom-level")).toHaveCSS("opacity", "0");
  if (!isPreview) {
    await page.getByRole("button", { name: "Add sketch", exact: true }).click();
    const attachment = form.getByAltText("Photo preview");
    await expect(attachment).toHaveCount(1);
    expect(await attachment.evaluate((image) => [image.naturalWidth, image.naturalHeight])).toEqual([1440, 1080]);
    caption("The attached PNG keeps its original 1440 × 1080 size.");
  }
}
