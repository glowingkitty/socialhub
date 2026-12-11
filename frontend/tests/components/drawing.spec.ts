import { expect, test } from "@playwright/test";
import { svgFile } from "../fixtures/document-attachments.mjs";

test("sketch snaps, erases, and restores strokes", async ({ page }) => {
  await page.goto("/dev/preview/SketchEditor?chrome=0");
  const board = page.getByRole("group", { name: "Drawing canvas" });
  await expect(board).toBeVisible();
  await expect(page.getByRole("button", { name: "Shape correction" })).toHaveAttribute("aria-pressed", "true");
  const box = (await board.boundingBox())!;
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
  const box = (await board.boundingBox())!;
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
