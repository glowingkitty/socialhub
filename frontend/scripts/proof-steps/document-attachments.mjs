import { documentFiles, svgFile } from "../../tests/fixtures/document-attachments.mjs";

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.waitFor();
  const notification = page.getByRole("button", { name: "Not now", exact: true });
  await notification.click({ timeout: 2_500 }).catch(() => {});
  await page.getByLabel("Choose an attachment").setInputFiles([...documentFiles, svgFile]);
  const composer = page.getByRole("dialog", { name: /^Send to/ });
  await composer.getByRole("img", { name: "Photo preview" }).waitFor();
  await composer.getByRole("button", { name: "Send", exact: true }).click();
  const card = log.getByRole("button", { name: "Preview of Workshop plan.pdf" });
  await card.waitFor();
  await card.locator("..").scrollIntoViewIfNeeded();
  caption("The first PDF page fills the chat card, with file details below.");
  await page.waitForTimeout(1400);
  await checkpoint("file-card");

  const viewer = page.getByRole("dialog", { name: "Fullscreen chat media" });
  const close = viewer.getByRole("button", { name: "Close fullscreen media" });
  await card.click();
  await viewer.getByRole("img", { name: "Workshop plan.pdf, page 1" }).waitFor();
  caption("The PDF opens in SocialHub, with Download still available.");
  await page.waitForTimeout(1500);
  await checkpoint("pdf-page-one");
  await viewer.getByRole("img", { name: "Workshop plan.pdf, page 1" }).dblclick();
  await viewer.locator('.cmv-pdf-scroll[data-zoomed="true"]').waitFor();
  caption("Double-click to zoom. Text is re-rendered at the new scale.");
  await page.waitForTimeout(1400);
  await checkpoint("pdf-zoom");
  await viewer.getByRole("button", { name: "Next page" }).click();
  await viewer.getByRole("img", { name: "Workshop plan.pdf, page 2" }).waitFor();
  caption("Next page renders the second page.");
  await page.waitForTimeout(1400);
  await close.click();
  await viewer.waitFor({ state: "hidden" });

  for (const { name } of documentFiles.slice(1)) {
    await log.getByRole("button", { name: new RegExp(`^Open ${name}`) }).click();
    await viewer.getByRole("img", { name: `Preview of ${name}` }).waitFor();
    caption(name.endsWith(".docx") ? "The Word attachment opens to a document snapshot." : "The Excel attachment opens to a worksheet snapshot.");
    await page.waitForTimeout(1300);
    await checkpoint(name.endsWith(".docx") ? "word-preview" : "sheet-preview");
    await close.click();
    await viewer.waitFor({ state: "hidden" });
  }

  await log.locator(".cm-grid .cm-tile").last().click();
  await viewer.getByRole("img", { name: /Workshop sign/ }).waitFor();
  caption("The SVG opens as a raster image.");
  await page.waitForTimeout(1300);
}
