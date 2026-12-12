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
  const second = document.getByRole("img", { name: "Workshop plan.pdf, page 2" });
  const fitted = await second.evaluate((canvas: HTMLCanvasElement) => canvas.width);
  await pane.dispatchEvent("wheel", { ctrlKey: true, deltaY: -67, clientX: center.x, clientY: center.y });
  await expect.poll(() => second.evaluate((canvas: HTMLCanvasElement) => canvas.width)).toBeGreaterThan(fitted * 1.8);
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

test("uses touch to swipe, pinch and double-tap the page", async ({ browser }, info) => {
  test.skip(info.project.name !== "phone", "Touch is covered at the phone viewport.");
  const context = await browser.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, deviceScaleFactor: 2 });
  try {
    const page = await context.newPage();
    await page.goto("/dev/preview/ChatPdfViewer?chrome=0");
    const client = await context.newCDPSession(page);
    const pane = page.locator(".cmv-pdf-scroll");
    const first = pane.getByRole("img", { name: "Workshop plan.pdf, page 1" });
    await expect(first).toBeVisible();
    const fit = await first.evaluate((canvas: HTMLCanvasElement) => canvas.width);
    const view = (await pane.boundingBox())!;
    const x = Math.round(view.x + view.width / 2);
    const y = Math.round(view.y + view.height / 2);
    const touch = (type: "touchStart" | "touchMove" | "touchEnd", xs: number[]) =>
      client.send("Input.dispatchTouchEvent", { type, touchPoints: xs.map((point, id) => ({ x: point, y, id })) });

    await touch("touchStart", [x + 80]);
    await touch("touchMove", [x - 80]);
    await touch("touchEnd", []);
    await expect(pane.getByRole("img", { name: "Workshop plan.pdf, page 2" })).toBeVisible();
    await page.getByRole("button", { name: "Previous page" }).click();
    await expect(first).toBeVisible();
    await touch("touchStart", [x - 30, x + 30]);
    await touch("touchMove", [x - 75, x + 75]);
    await touch("touchEnd", []);
    await expect.poll(() => first.evaluate((canvas: HTMLCanvasElement) => canvas.width)).toBeGreaterThan(fit * 2);

    await page.touchscreen.tap(x, y);
    await page.touchscreen.tap(x, y);
    await expect(pane).toHaveAttribute("data-zoomed", "false");
    await page.touchscreen.tap(x, y);
    await page.touchscreen.tap(x, y);
    await expect(pane).toHaveAttribute("data-zoomed", "true");
  } finally {
    await context.close();
  }
});
