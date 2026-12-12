import { expect, test } from "@playwright/test";

test("renders visible PDF pixels and moves between pages without a browser PDF viewer", async ({ page }) => {
  await page.addInitScript(() => Object.defineProperty(navigator, "pdfViewerEnabled", { value: false }));
  await page.goto("/dev/preview/ChatPdfViewer?chrome=0");
  const document = page.getByRole("region", { name: "Workshop plan.pdf" });
  const first = document.getByRole("img", { name: "Workshop plan.pdf, page 1" });
  await expect(first).toBeVisible();
  const colors = await first.evaluate((canvas: HTMLCanvasElement) => {
    const pixels = canvas.getContext("2d")?.getImageData(0, 0, canvas.width, canvas.height).data ?? [];
    let dark = 0;
    for (let i = 0; i < pixels.length; i += 4) {
      if (pixels[i] < 180 && pixels[i + 3] === 255) dark++;
    }
    return dark;
  });
  expect(colors).toBeGreaterThan(1_000);
  const pane = document.locator(".cmv-pdf-scroll");
  const dpi = await page.evaluate(() => window.devicePixelRatio);
  const initial = await first.evaluate((canvas: HTMLCanvasElement) => ({ backing: canvas.width, display: canvas.getBoundingClientRect().width }));
  expect(Math.abs(initial.backing - initial.display * dpi)).toBeLessThan(2);

  const bounds = (await pane.boundingBox())!;
  const center = { x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2 };
  await page.mouse.dblclick(center.x, center.y);
  await expect(pane).toHaveAttribute("data-zoomed", "true");
  await expect.poll(() => first.evaluate((canvas: HTMLCanvasElement) => canvas.width)).toBeGreaterThan(initial.backing * 1.95);
  const scroll = await pane.evaluate((el) => el.scrollTop);
  await page.mouse.move(center.x, center.y);
  await page.mouse.down();
  await page.mouse.move(center.x, center.y - 60, { steps: 4 });
  await page.mouse.up();
  expect(await pane.evaluate((el) => el.scrollTop)).toBeGreaterThan(scroll);
  await page.mouse.dblclick(center.x, center.y);
  await expect(pane).toHaveAttribute("data-zoomed", "false");

  await page.mouse.move(bounds.x + bounds.width * 0.75, center.y);
  await page.mouse.down();
  await page.mouse.move(bounds.x + bounds.width * 0.25, center.y, { steps: 4 });
  await page.mouse.up();
  await expect(document.getByRole("img", { name: "Workshop plan.pdf, page 2" })).toBeVisible();
  await document.getByRole("button", { name: "Previous page" }).click();
  await expect(first).toBeVisible();
  await document.getByRole("button", { name: "Next page" }).click();
  await expect(document.getByRole("img", { name: "Workshop plan.pdf, page 2" })).toBeVisible();
  await expect(document.getByRole("button", { name: "Next page" })).toBeDisabled();
});

test("shows a clear error for a damaged PDF", async ({ page }) => {
  await page.goto("/dev/preview/ChatPdfViewer?chrome=0&variant=invalid");
  await expect(page.getByRole("status")).toContainText("Use Download");
});

test("fills the PDF card with the first page and shows the encrypted summary below", async ({ page }) => {
  await page.goto("/dev/preview/ChatFiles?chrome=0&variant=pdf");
  const card = page.locator(".cf-file");
  const image = card.locator("img");
  await expect(image).toBeVisible();
  await expect(card).toContainText("270 KB · 2 pages");
  await expect(card).toContainText("The workshop starts at 10:00 on Saturday.");
  await expect(card.getByRole("button", { name: "Download Workshop plan.pdf" })).toBeVisible();
  expect(await image.evaluate((img: HTMLImageElement) => img.clientWidth / img.closest(".cf-file")!.clientWidth)).toBeGreaterThan(0.98);
  expect((await image.boundingBox())!.y).toBeLessThan((await card.getByRole("button", { name: /^Open Workshop/ }).boundingBox())!.y);
});
