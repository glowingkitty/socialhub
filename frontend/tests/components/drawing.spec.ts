import { expect, test } from "@playwright/test";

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
