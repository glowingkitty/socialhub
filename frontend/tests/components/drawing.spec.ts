import { expect, test } from "@playwright/test";
import { svgFile } from "../fixtures/document-attachments.mjs";

test("sketch snaps, erases, and restores strokes", async ({ page }) => {
  await page.goto("/dev/preview/SketchEditor?chrome=0");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  await expect(board).toBeVisible();
  await expect(page.getByRole("button", { name: "Shape correction" })).toHaveAttribute("aria-pressed", "true");
  const box = (await board.locator(".drawing-paper").boundingBox())!;
  const x = box.x + box.width * 0.2, y = box.y + box.height * 0.4;
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x + box.width * 0.3, y + 3, { steps: 8 });
  await page.mouse.move(x + box.width * 0.6, y + 1, { steps: 8 });
  await page.mouse.up();
  const line = board.locator("polyline");
  await expect(line).toHaveAttribute("points", /^\S+ \S+$/);
  await page.getByRole("button", { name: "Eraser" }).click();
  await page.mouse.click(x + box.width * 0.3, y);
  await expect(line).toHaveCount(0);
  await page.getByRole("button", { name: "Undo drawing" }).click();
  await expect(line).toHaveCount(1);
  await page.getByRole("button", { name: "Redo drawing" }).click();
  await expect(line).toHaveCount(0);
  await page.getByRole("button", { name: "Shape correction" }).click();
  await expect(page.getByRole("button", { name: "Shape correction" })).toHaveAttribute("aria-pressed", "false");
});

test("photo drawing zoom is independent of the crop", async ({ page }) => {
  await page.goto("/dev/preview/PhotoEditor?chrome=0&variant=drawing");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  await expect(board).toHaveAttribute("data-zoom", "1.00");
  await board.focus();
  await page.keyboard.press("+");
  await expect(board).toHaveAttribute("data-zoom", "1.25");
  const box = (await board.boundingBox())!;
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  await expect(board.locator("circle")).toHaveCount(1);
  await page.getByRole("tab", { name: "Crop and rotate" }).click();
  await expect(page.getByRole("group", { name: /^Crop area/ })).toBeVisible();
  await page.getByRole("tab", { name: "Draw" }).click();
  await expect(board.locator("circle")).toHaveCount(1);
});


test("only the public profile picture crop offers drawing", async ({ page }) => {
  await page.goto("/dev/preview/ProfileImagePicker?chrome=0&variant=cropping");
  await expect(page.getByRole("group", { name: "Crop your private photo", exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Draw", exact: true })).toHaveCount(0);
  await page.goto("/dev/preview/ProfileImagePicker?chrome=0&variant=publicCropping");
  await page.getByRole("button", { name: "Draw", exact: true }).click();
  await expect(page.getByRole("group", { name: "Drawing canvas" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Shape correction" })).toHaveAttribute("aria-pressed", "true");
});


test("two touch pointers zoom the photo without leaving an accidental stroke", async ({ page }) => {
  await page.goto("/dev/preview/PhotoEditor?chrome=0&variant=drawing");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  await expect(board).toHaveAttribute("data-zoom", "1.00");
  const box = (await board.boundingBox())!;
  const session = await page.context().newCDPSession(page);
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: x - 30, y, id: 1 }] });
  await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: [{ x: x - 30, y, id: 1 }, { x: x + 30, y, id: 2 }] });
  await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [{ x: x - 60, y, id: 1 }, { x: x + 60, y, id: 2 }] });
  await expect(board).toHaveAttribute("data-zoom", "2.00");
  await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect(board.locator("polyline, circle")).toHaveCount(0);
  await session.detach();
});

test("an uploaded SVG can be annotated as a raster photo in chat", async ({ page }) => {
  await page.goto("/dev/preview/ChatMediaComposer?chrome=0");
  const composer = page.getByRole("dialog", { name: /Send to/ });
  await composer.locator('input[type="file"]').setInputFiles(svgFile);
  await composer.getByRole("button", { name: "Draw", exact: true }).click();
  const editor = page.getByRole("dialog", { name: "Edit photo" });
  const canvas = editor.getByRole("group", { name: "Drawing canvas" });
  await expect(canvas).toBeVisible();
  const box = (await canvas.boundingBox())!;
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  await expect(canvas.locator("circle")).toHaveCount(1);
  await editor.getByRole("button", { name: "Done" }).click();
  await expect(editor).toHaveCount(0);
  await expect(composer.getByRole("img", { name: "Photo preview" })).toBeVisible();
});

test("shape correction snaps a near-closed circle after a rectangle", async ({ page }) => {
  await page.goto("/dev/preview/SketchEditor?chrome=0");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  await expect(board).toBeVisible();
  const box = (await board.locator(".drawing-paper").boundingBox())!;
  const left = box.x + box.width * 0.1;
  const top = box.y + box.height * 0.2;
  await page.mouse.move(left, top);
  await page.mouse.down();
  for (const [x, y] of [[85, 0], [85, 55], [0, 55], [0, 0]]) {
    await page.mouse.move(left + x, top + y, { steps: 6 });
  }
  await page.mouse.up();
  const center = box.x + box.width * 0.7;
  await page.mouse.move(center + 30, top + 55);
  await page.mouse.down();
  for (let i = 1; i <= 30; i++) {
    const angle = i * (2 * Math.PI - 0.32) / 30;
    await page.mouse.move(center + 30 * Math.cos(angle), top + 55 + 29 * Math.sin(angle));
  }
  await page.mouse.up();
  const lines = board.locator("polyline");
  await expect(lines).toHaveCount(2);
  await expect(lines.first()).toHaveAttribute("points", /^(\S+ ){4}\S+$/);
  await expect(lines.last()).toHaveAttribute("points", /^(\S+ ){72}\S+$/);
});

test("pinching and panning a sketch preserve canvas coordinates and leave no stray ink", async ({ page }) => {
  await page.goto("/dev/preview/SketchEditor?chrome=0");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  await expect(board).toHaveAttribute("data-zoom", "1.00");
  const box = (await board.boundingBox())!;
  const fitted = (await board.locator(".drawing-paper").boundingBox())!;
  expect(fitted.width / fitted.height).toBeCloseTo(4 / 3);
  expect(box.height).toBeGreaterThanOrEqual(fitted.height);
  const x = box.x + box.width / 2, y = box.y + box.height / 2;
  const session = await page.context().newCDPSession(page);
  const pair = (radius: number, dx = 0, dy = 0) => [
    { x: x + dx - radius, y: y + dy, id: 1 }, { x: x + dx + radius, y: y + dy, id: 2 },
  ];
  await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: pair(30) });
  await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: pair(90) });
  await expect(board).toHaveAttribute("data-zoom", "3.00");
  await expect(page.getByRole("button", { name: "300%" })).toBeVisible();
  const enlarged = (await board.locator(".drawing-layer").boundingBox())!;
  expect(enlarged.y).toBeLessThan(box.y + 1);
  expect(enlarged.y + enlarged.height).toBeGreaterThan(box.y + box.height - 1);
  expect(enlarged.width).toBeCloseTo(fitted.width * 3);
  await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: pair(90, 32, 24) });
  await expect(board).toHaveAttribute("data-zoom", "3.00");
  await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [pair(90, 32, 24)[0]] });
  await session.send("Input.dispatchTouchEvent", { type: "touchMove", touchPoints: [pair(90, 20, 24)[0]] });
  await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  const marks = board.locator("polyline, circle");
  await expect(marks).toHaveCount(0);

  const finger = [{ x: x + 32, y: y + 24, id: 1 }];
  await session.send("Input.dispatchTouchEvent", { type: "touchStart", touchPoints: finger });
  await session.send("Input.dispatchTouchEvent", { type: "touchEnd", touchPoints: [] });
  await expect(marks).toHaveCount(1);
  expect(Number(await marks.first().getAttribute("cx"))).toBeCloseTo(720, 1);
  expect(Number(await marks.first().getAttribute("cy"))).toBeCloseTo(540, 1);

  await page.getByRole("button", { name: "Fit canvas to screen" }).click();
  await expect(board).toHaveAttribute("data-zoom", "1.00");
  // A pen at the fitted center lands at the same canvas coordinate as the finger after panning.
  for (const [type, buttons] of [["mousePressed", 1], ["mouseReleased", 0]] as const) {
    await session.send("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons, clickCount: 1, pointerType: "pen" });
  }
  await expect(marks).toHaveCount(2);
  await expect(marks.last()).toHaveAttribute("cx", "720");
  await expect(marks.last()).toHaveAttribute("cy", "540");
  await session.detach();
});

test("pen presets preview their size, survive reopening, and keep width when snapping", async ({ page }) => {
  await page.goto("/dev/preview/SketchEditor?chrome=0");
  const medium = page.getByRole("button", { name: "Medium pen" });
  const thick = page.getByRole("button", { name: "Thick pen" });
  const thin = page.getByRole("button", { name: "Thin pen" });
  await expect(medium).toHaveAttribute("aria-pressed", "true");
  await expect(thin.locator("span")).toHaveCSS("width", "6px");
  await expect(thick.locator("span")).toHaveCSS("width", "20px");
  await thick.click();
  await page.reload();
  await expect(thick).toHaveAttribute("aria-pressed", "true");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  const box = (await board.locator(".drawing-paper").boundingBox())!;
  const x = box.x + box.width * 0.2, y = box.y + box.height * 0.35;
  await board.focus();
  await page.keyboard.press("+");
  await expect(board).toHaveAttribute("data-zoom", "1.25");
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x + box.width * 0.28, y + 3, { steps: 7 });
  await page.mouse.move(x + box.width * 0.55, y, { steps: 7 });
  await page.mouse.up();
  const line = board.locator("polyline");
  await expect(line).toHaveAttribute("points", /^\S+ \S+$/);
  expect(Number(await line.getAttribute("stroke-width"))).toBeCloseTo(25.92);
  await thin.click();
  await page.getByRole("button", { name: "Fit canvas to screen" }).click();
  expect(Number(await line.getAttribute("stroke-width"))).toBeCloseTo(25.92);
  await page.mouse.click(x, y + 50);
  expect(Number(await board.locator("circle").getAttribute("r"))).toBeCloseTo(2.7);
});


test("the zoom percentage fades and tapping it resets the sketch to 100%", async ({ page }) => {
  await page.goto("/dev/preview/SketchEditor?chrome=0");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  await board.focus();
  await page.keyboard.press("+");
  const percentage = page.getByRole("button", { name: "125%" });
  await expect(percentage).toBeVisible();
  await expect(percentage).toHaveCount(0);
  await expect(page.locator(".drawing-zoom-level")).toHaveCSS("opacity", "0");
  await expect(board).toHaveAttribute("data-zoom", "1.25");
  await page.keyboard.press("+");
  await page.getByRole("button", { name: "156%" }).click();
  await expect(page.getByRole("button", { name: "100%" })).toBeVisible();
  await expect(board).toHaveAttribute("data-zoom", "1.00");
  await expect(page.getByRole("button", { name: "Fit canvas to screen" })).toHaveCount(0);
});
