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
  await document.getByRole("button", { name: "Next page" }).click();
  await expect(document.getByRole("img", { name: "Workshop plan.pdf, page 2" })).toBeVisible();
  await expect(document.getByRole("button", { name: "Next page" })).toBeDisabled();
});

test("shows a clear error for a damaged PDF", async ({ page }) => {
  await page.goto("/dev/preview/ChatPdfViewer?chrome=0&variant=invalid");
  await expect(page.getByRole("status")).toContainText("Use Download");
});
